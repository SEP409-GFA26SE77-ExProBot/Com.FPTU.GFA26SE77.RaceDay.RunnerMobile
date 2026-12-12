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

Push clicks open native registrations, registration details, event details or results.
Unrecognized/external URLs are not opened. The inbox remains available if push permission is denied.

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
