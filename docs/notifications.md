# Runner notifications

## Configuration

- Android configuration: `android/app/google-services.json`, package `com.example.runner_mobile`.
- Google Services Gradle plugin is enabled in `android/settings.gradle.kts` and `android/app/build.gradle.kts`.
- Dependencies: `firebase_core`, `firebase_messaging`, `flutter_local_notifications`, `device_info_plus`.
- Android permission: `POST_NOTIFICATIONS`. Both foreground and background notifications use `raceday_default`.
- No Firebase keys belong in `.env`. Backend credentials stay on WebAPI.
- This repository has no iOS target. Android behavior was verified; iOS needs its own native target/configuration.

## Same source as UserWeb

Runner notifications already produced by WebAPI include payment received, ticket confirmed,
registration rejected, kit pickup reminders, reminders the day before the race and 60 minutes
before the start, race started and results published. Organizer-only notifications remain
subject to the backend's recipient and access rules.

The app uses these existing endpoints with the signed-in runner's Bearer token:

| Action | Endpoint |
| --- | --- |
| Register/refresh device | `POST /api/v1/iam/me/push-tokens` |
| Remove device on logout | `POST /api/v1/iam/me/push-tokens/remove` |
| List inbox | `GET /api/v1/event/notifications/me?page=1&pageSize=20&onlyUnread=false` |
| Read one | `POST /api/v1/event/notifications/{id}/read` |
| Read all | `POST /api/v1/event/notifications/read-all` |

Push clicks use `NotificationTarget` and `runnerNotificationDestination` to open native screens.
The inbox remains available if push permission is denied.

## Native link routing

| UserWeb path | Native destination |
| --- | --- |
| `/results` | Results hub, or the event leaderboard when `eventId` is supplied in the URL/payload |
| `/results/{eventId}?distanceId=...` | Event leaderboard with the selected distance |
| `/photos?eventId=...&bib=...` | Photo search with the event and BIB preserved |
| `/photos?photoId=...` | Photo detail |
| `/certificates`, `/certificates/{registrationId}` | Certificate list/detail |
| `/payments?paymentId=...` | Payment history, optionally focused on one owned payment |
| `/payments/{paymentId}/continue` | Resolve the owned payment to its individual/group registration before opening checkout |
| `/disputes`, `/disputes/detail?complaintId=...` | Complaint list/detail |
| `/dispute/{eventId}?distanceId=...` | Complaint form restricted to the linked event/distance |
| `/registered-events` | Registered events |

Existing registration and event links remain supported. Inbox metadata is preserved,
including event, distance and registration identifiers. A payment return/link does not establish payment success.

Relative paths, `https://raceday.site/...`, `https://www.raceday.site/...`, and
`raceday://runner/...` use the same routing. Other hosts, credentials, unexpected ports,
unsupported schemes and unsupported paths are rejected. External app links wait in
the existing pending-open notifier until the authenticated Home screen is ready.
The existing `raceday://payment-return` handling remains separate.

Android registers the `raceday://runner` scheme and selected HTTPS runner paths.
Opening HTTPS links directly from another app additionally requires each domain to
serve a matching `/.well-known/assetlinks.json` for `com.example.runner_mobile` and
the signing certificate of the installed build. Hosting/domain verification is separate
from this app change; notification taps and custom-scheme links do not depend on it.

## Local verification (13/12/2026)

The test build uses `.env` with `API_URL=http://localhost:5081`, translated to
`http://10.0.2.2:5081` on the Android emulator. The API test process on 5081 uses
the local Docker PostgreSQL on port 5433; the existing API on 5080 is left running.
If using a different local API port, update `.env` and rebuild the app.

Verified with Mobile MCP on Pixel_6 / Android 16 and the local fixture account
`stafftest.runner02`:

- Permission prompt after login and a registered Android device visible through `GET /api/v1/iam/me/push-tokens`.
- Actual FCM delivery while the app is foregrounded and backgrounded: one success, zero failures for each send.
- Tapping either notification opens the native registration list.
- Two local sample inbox records, opening one changes unread count 2 → 1, read-all changes it to 0.
- Logout returns to the login page and removes the registered device from WebAPI.

The existing authenticated endpoint `POST /api/v1/iam/me/push-tokens/test` was used
to send real FCM test messages. Sample inbox rows are clearly labeled “Kiểm thử RunnerMobile”
and were created only for this local fixture account. No production API was used.

Automated validation: `flutter analyze --no-pub` and `flutter test --no-pub` (119 tests).
Native build: `flutter build apk --debug --no-pub`.

## Routing validation (14/12/2026)

- `flutter test --no-pub`: 159 tests passed, including routing identifiers, specific-resource navigation, pending links before Home and taps while Home is mounted.
- `flutter analyze --no-pub --no-fatal-infos`: no errors or warnings; the existing brace-style info at `group_registration_screen.dart:308` remains.
- `flutter build apk --debug --no-pub`: passed.
- This routing change has not been verified on a device with real FCM taps or domain-associated HTTPS links.
