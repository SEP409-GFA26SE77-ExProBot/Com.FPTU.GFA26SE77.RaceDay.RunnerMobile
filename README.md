# RaceDay Runner Mobile App

This is the Flutter mobile and web client for the RaceDay application.

## Install on an Android phone using the hosted backend

The app uses `https://api.raceday.site` by default. In the project root, `.env`
contains:

```dotenv
API_URL=https://api.raceday.site
```

The phone only needs internet access; a local backend and the same Wi-Fi network
are not required.

Build an APK to copy to your phone:

```powershell
flutter pub get
flutter build apk --release
```

The installable file is `build/app/outputs/flutter-apk/app-release.apk`. Copy it
to your Android phone, open it, and allow installation from that source when
Android asks. This build currently uses the project's debug signing key for
direct installation; configure a release signing key before store distribution.

This repository has no iOS target, so this APK is for Android phones.

## Android push notifications

Place the Firebase Android app configuration at `android/app/google-services.json`.
Its package must match `com.example.runner_mobile`. Firebase configuration is read
from this native file; `.env` is only needed for the backend URL.

After login or session restoration, the app requests notification permission and
registers its FCM token with WebAPI. Logout removes the token. The bell opens the
same notification inbox used by UserWeb, including unread filters and read actions.
Foreground notifications use the Android channel `raceday_default`.

See [notification setup and local verification](docs/notifications.md).

## Local backend development

The remaining setup instructions use a backend running on your computer. Follow
them only when developing against a local backend instead of the hosted API.

### Before you start

Make sure you have:

- Flutter installed and available in your terminal.
- Docker Desktop running.
- The backend project available so you can run its Docker Compose file.

## Run the backend

From the backend project directory, start the API:

```powershell
docker compose -f deploy/docker-compose.yml --profile api up -d --build
```

The API listens on port `5080`.

## Run the app on a physical phone

The phone and the computer running the backend must be connected to the same Wi-Fi network.

### 1. Allow API traffic through Windows Firewall

Open PowerShell **as Administrator** and run:

```powershell
New-NetFirewallRule -DisplayName "Docker Backend 5080" -Direction Inbound -LocalPort 5080 -Protocol TCP -Action Allow
```

### 2. Find your computer's local IP address

Open Command Prompt and run:

```text
ipconfig
```

Under **Wireless LAN adapter Wi-Fi**, copy the **IPv4 Address**. For example:

```text
192.168.1.6
```

### 3. Configure the app

Create a file named `.env` in the project root. Set `API_URL` to your computer's IP address and port `5080`:

```text
API_URL=http://192.168.1.6:5080
```

Replace `192.168.1.6` with your own IPv4 address. Do not use `localhost` on a physical phone because it refers to the phone itself.

Start the Flutter app with your phone connected:

```powershell
flutter run
```

## Run the app on the web

### 1. Configure the API URL

In the project's `.env` file, use:

```text
API_URL=http://localhost:5080
```

### 2. Allow the web app in the backend

Copy the URL shown by Flutter when the web app starts, for example `http://localhost:xxxxx`, and add it to `ALLOWS_CORS` in the backend `.env` file.

### 3. Restart the backend

Run this command again from the backend project directory so the CORS setting is applied:

```powershell
docker compose -f deploy/docker-compose.yml --profile api up -d --build
```

Then start the Flutter web app:

```powershell
flutter run -d chrome
```

## Runner features

- Guest access matches UserWeb: browse events and courses, view published results,
  search/download/share BIB photos before signing in. Registration, personal
  activity and photo reports still require login; cancelling login returns to the
  public screen.
- Account registration, email OTP verification/resend, password recovery and password change.
- Event discovery, registration, health declarations, payment and BIB/QR tickets.
- Registration forms match UserWeb's medication field, CCCD/passport validation,
  profile identity lock and per-member BIB names. Each group member has a combined
  personal/health form and must explicitly accept the health commitment; the final
  group confirmation covers payment. New forms no longer offer medical document
  upload; previously saved document references remain available on existing tickets.
- Profile editing and avatar upload (JPG/PNG/WEBP/GIF, up to 2MB).
- Identity photo (CCCD/Căn cước or passport) in the profile. A readable CCCD QR fills or corrects the form and the runner saves it. A complete profile, photo included, is required before registering and before showing the check-in QR.
- Group registration asks for each member's email first. Members with a RaceDay account are filled from their masked profile, which cannot be edited here.
- **Hoạt động** tab: BIB photo search, photo download/report, personal results,
  certificates, payment/refund history and complaints with evidence attachments.
- Event details and tickets link to the published leaderboard and the course map
  for each distance. Registration workflow and race status are displayed separately.
- Certificates are exported as PNG images after the API confirms eligibility.
- Prize receipt confirmation requires 1–5 private JPG/PNG/WEBP images (up to 5 MB
  each). Unreceived-prize reports accept an optional note and optional images.
  Uploads retain their references for retry, and changed award states require a
  ticket refresh. Prize and complaint details show the private evidence in-app;
  expired links are refreshed and storage requests do not include session tokens.
- Refund requests require the receiving bank, account number and account holder name, alongside the system-error claim. Account numbers remain strings to preserve leading zeroes.
- Payment history lets the runner add or edit bank details while a refund is `requested`, including automatic/older claims without a bank account. After approval, details are read-only and the status is “Đã duyệt — chờ chuyển khoản”.
- A refund becomes completed only after the manager confirms the external transfer with a receipt. The runner can view the receipt and approval/transfer times in payment history. A quote or approval alone does not mean money has been transferred.

These features use the existing WebAPI contracts. BIB searches only return matched,
published photos. OCR processing and photo publication remain server/photographer tasks.
The backend's existing photo access rules still apply; BIB ownership is not restricted
by the mobile client. Course maps use OpenStreetMap tiles and need internet access.

## Android payment return

The Android app accepts `raceday://payment-return?registrationId=<uuid>`.
Opening a link only triggers an authenticated reload; URL payment statuses are never trusted.
An open checkout also refreshes when the app resumes.

For browser checkout to return to the Android app, host the bundled
`web/payment-return.html` on an HTTP/HTTPS origin reachable by the phone and configure:

```dotenv
PAYMENT_RETURN_URL=https://your-runner-host/payment-return.html
PAYMENT_CANCEL_URL=https://your-runner-host/payment-return.html
```

The app adds the registration ID and native-client flag automatically. The callback
page offers an **Mở ứng dụng RaceDay** link if the browser blocks automatic opening.
Without a hosted callback, return to the app manually and use **Kiểm tra thanh toán**.
No backend redirect endpoint is required. This repository currently has no iOS target;
the native return configuration here is for Android.

## Verification

```powershell
flutter analyze
flutter test
flutter build web
flutter build apk --debug
```

`test/runner_activity_test.dart` covers the added API contracts, account forms, photo
pagination/report retries, certificate eligibility, result publication, refund guards,
race statuses, callback validation and narrow/tablet layouts. Device file pickers,
live PayOS redirects, SMTP delivery and OCR accuracy require testing with their configured services.
