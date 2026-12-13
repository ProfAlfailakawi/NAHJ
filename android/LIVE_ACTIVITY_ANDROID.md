# Android live notification — NAHJ

## What it does

The Android app keeps one ongoing notification for the highest-priority live card returned by the same server-side moment selector used by the iPhone feature. It covers approval, emergency, escalation, connector, training, request, and teaching moments with fixed Arabic and English labels. The notification opens Nahj for review; it never approves, rejects, pays, or changes a request.

The server sends FCM data-only start, update, and end events. The app validates expiry, revision, opaque event key, account binding, and the device-key hash before rendering. The phone also refreshes the authenticated `GET /api/push/live-state?cap=2` while the app opens and through a 15-minute JobScheduler while the card is active. The system may delay that periodic job in Doze. Old cards time out after three hours.

## Privacy and permissions

- FCM fields are an allowlist of fixed enums, bounded counts, timestamps, expiry, revision, and opaque hashes. Names, titles, messages, amounts, record details, URLs, and raw event IDs are excluded.
- The secure lock-screen public version says only “تحديث التطبيق” / “App update”.
- `POST_NOTIFICATIONS` is requested only after a real card is waiting, with a short localized explanation first.
- FCM handling makes no network request. Tap and “Review now” open the app; “Hide” dismisses locally.
- Device registration is authenticated and CSRF-protected. Token revocation is delete-only and idempotent. The server stores a hashed device binding and revocation generation.

## Operations and rollout

The server sender is fail-closed and off unless `NAHJ_ANDROID_LIVE_FCM=1`. It uses the existing Firebase project and Cloud Run metadata credentials; no service-account key is added. `google-services.json` is a local ignored build input and must never be committed. Android versionCode is 7 (`1.0.4`).

Deploy the server first, set the feature flag only after the matching Android build is available, and then distribute the Android build through the existing channel. Rollback by unsetting `NAHJ_ANDROID_LIVE_FCM`; the previous notification refresh remains available. No server deployment, Play upload, real FCM send, or device/emulator test is included in this change.

Android Live Updates are not promoted: this card can reflect future and waiting states, which do not consistently meet the active, user-initiated, time-sensitive eligibility criteria. Guidance checked 2026-12-13: [Android Live Update requirements](https://developer.android.com/develop/ui/views/notifications/live-update), [FCM priority](https://firebase.google.com/docs/cloud-messaging/android-message-priority), [FCM message handling](https://firebase.google.com/docs/cloud-messaging/android/receive-messages).
