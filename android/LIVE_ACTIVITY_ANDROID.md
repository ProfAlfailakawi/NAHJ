# Android live notification — NAHJ

The existing approval card uses one ongoing notification with a periodic read and a timeout. The secure lock screen uses the fixed public text “تحديث التطبيق” / “App update”; it contains no approval reason, name or record detail. Third-party approval requests remain ordinary notifications even on Android 16. Doze can delay the periodic read.

`LiveKit` is linked and verified byte-for-byte against Order's source. Native FCM registration and remote start/update/end are still unconnected. No real FCM or Android device rendering was tested. Rolling back the app restores the previous notification; no server deployment is included in this PR.

Android 16 eligibility checked 2026-12-12: https://developer.android.com/develop/ui/views/notifications/live-update
