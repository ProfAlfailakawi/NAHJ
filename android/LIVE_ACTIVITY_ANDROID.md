# Android live notification — NAHJ

The existing approval card uses one ongoing notification with a periodic read and a timeout. The secure lock screen uses the fixed public text “تحديث التطبيق” / “App update”; it contains no approval reason, name or record detail. Android 16 promotion is a system decision; older versions show the ordinary notice. Doze can delay the periodic read.

`LiveKit` is linked and verified byte-for-byte against Order's source. Native FCM registration and remote start/update/end are still unconnected. No real FCM or Android device rendering was tested. Rolling back the app restores the previous notification; no server deployment is included in this PR.
