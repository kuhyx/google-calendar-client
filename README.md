# Calendar

Google Calendar for Linux and Android: all events of all your calendars, in a
month, a week, a day or a list. You can add, change and remove events, also
without a network; changes are sent when it is back. Each one can be undone.
A Google Maps link with coordinates in the place of an event, such as
`https://maps.google.com/?q=50.07035,18.92154`, shows as a map, not as a link.
An event that Google Maps made of a trip shows its two ends on a map and opens
in [OSM Transit](https://github.com/kuhyx/osm-transit-planner).
An event you are invited to asks whether you are coming: yes, maybe or no. Not
in a calendar that is only shared with you to look at: Google takes no answer
there.
The app talks to Google directly, there is no server in between.

## Build

Google only lets registered apps in, so a build needs a registration:

1. Make a project at <https://console.cloud.google.com> and enable the
   [Google Calendar API](https://console.cloud.google.com/apis/library/calendar-json.googleapis.com).
2. Set up the consent screen and publish it. While it is in testing, Google
   ends every sign-in after 7 days.
3. Make an OAuth client of the type "Desktop app". It works on Android too.
4. Type its ID and secret in at the first start, or build them in:

```sh
flutter build linux --release \
  --dart-define=GCAL_CLIENT_ID=... --dart-define=GCAL_CLIENT_SECRET=...
```

Linux needs `libsecret` and a keyring, where the sign-in is kept.

A phone without a browser shows the Google accounts of its own settings instead.
For those Google has to know the build itself: make a second OAuth client of the
type "Android", with the package name `com.kuhy.google_calendar_client` and the
SHA-1 of the signing key. It may be in another project, if that one also has the
Google Calendar API and a published consent screen.

Without that client, or if Google refuses, the phone signs in through a
computer: connect it with USB debugging, press "Sign in with Google" in the app
and run `scripts/sign_in_phone.sh`.

On the PC, `google_calendar_client --sign-in=me@example.com` goes straight to
Google's page for that account. While the phone waits for a computer, it also
takes a sign-in of the same registration: `POST /` with `state` and
`refresh_token` (`OAuth.signIn` in `lib/google/oauth.dart`).

## Events from other apps

On Android the app is one of those that open when another app adds an event
(`Intent.ACTION_INSERT` on `CalendarContract.Events`): the form comes up filled
in. Several events at once go in one intent with the action
`com.kuhy.google_calendar_client.ADD_EVENTS` and the text extra `events`, a JSON
list. You see them all, pick the calendar and add them with one tap.

```json
[{"title": "Walk", "start": 1798225200000, "end": 1798227300000,
  "location": "Home", "description": "2 km"}]
```

Times are milliseconds since 1970. `allDay` and `rule` (`FREQ=WEEKLY`) may be
there too.

Apps signed with the same key can also read what all of them keep here, and
nothing else of the calendar: `tasks` of the provider
`com.kuhy.google_calendar_client.keep`. The to-do app of `universal-todo-lock`
does. There you can choose other days for a task: `choose` puts them on the
event as `myStarts` and `myDeadline`, and its page here shows them. The event
itself stays on its day.

## Without a screen

`calendar` does it from a terminal or a script, on a PC where the app is signed
in. It asks Google itself, so the app may be open or closed.

```sh
calendar list --from 2026-12-28 --to 2026-12-31
calendar add "Call mum" --at "2026-12-28 18:00" --minutes 15 --popup 0 --mail 60
calendar change ID --at "2026-12-29 18:00" --color tomato
calendar delete ID
```

`calendar list` ends each line with the ID. `--json` before the command prints
what Google says, and `calendar help add` shows all options. Guests get no
email about a change. `scripts/deploy.sh pc` installs it; to only build it:
`dart build cli --target bin/calendar.dart`. It needs `secret-tool` (libsecret).

## Try it without Google

In the browser: <https://kuhy.duckdns.org/apps/calendar/>. It starts with
invented events and keeps what you add in your browser. On your own computer:

```sh
dart run tool/demo.dart
GCAL_SERVER=http://127.0.0.1:8099 GCAL_PROFILE=demo flutter run -d linux
```

## Not in it

Showing reminders (Google's own app and email do that), tasks, and moving events
by dragging.

## License

MIT
