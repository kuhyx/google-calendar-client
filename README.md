# Calendar

Google Calendar for Linux and Android: all events of all your calendars, in a
month, a week, a day or a list. You can add, change and remove events, also
without a network; changes are sent when it is back. Each one can be undone.
A Google Maps link with coordinates in the place of an event, such as
`https://maps.google.com/?q=50.07035,18.92154`, shows as a map, not as a link.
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

A phone without a browser signs in through a computer: connect it with USB
debugging, press "Sign in with Google" in the app and run
`scripts/sign_in_phone.sh`.

On the PC, `google_calendar_client --sign-in=me@example.com` goes straight to
Google's page for that account. While the phone waits for a computer, it also
takes a sign-in of the same registration: `POST /` with `state` and
`refresh_token` (`OAuth.signIn` in `lib/google/oauth.dart`).

## Try it without Google

In the browser: <https://kuhy.duckdns.org/apps/calendar/>. It starts with
invented events and keeps what you add in your browser. On your own computer:

```sh
dart run tool/demo.dart
GCAL_SERVER=http://127.0.0.1:8099 GCAL_PROFILE=demo flutter run -d linux
```

## Not in it

Reminders, answering invitations, tasks, and moving events by dragging.

## License

MIT
