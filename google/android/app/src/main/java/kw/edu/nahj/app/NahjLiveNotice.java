package kw.edu.nahj.app;

import android.Manifest;
import android.app.Notification;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.util.Log;
import android.webkit.CookieManager;
import androidx.core.app.NotificationChannelCompat;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import androidx.core.content.ContextCompat;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import org.json.JSONObject;
import java.security.MessageDigest;
import java.util.Map;
import kw.edu.livekit.LivePrivacy;
import kw.edu.livekit.LiveFcm;

/**
 * The ongoing «waiting for you» notification. Android has no Live Activity and this app has no Firebase Cloud
 * Messaging, so the reading is fetched when the app is opened or left and then about every 15 minutes by JobScheduler
 * while the notification is up (free; the system may delay it in Doze). It disappears after three hours without a
 * successful reading, so an old number is never shown as current. Nothing can be decided from it.
 */
final class NahjLiveNotice {

    private static final String TAG = "NahjLive";
    private static final String PREFS = "nahj.live";
    private static final String CHANNEL = "nahj_approvals_live";
    private static final int ID = 5101;
    private static final int JOB_ID = 5102;
    private static final long STALE_MS = 3 * 60 * 60 * 1000L;
    static final String HIDE = "kw.edu.nahj.app.HIDE_APPROVALS";

    private NahjLiveNotice() {}

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    /** «إخفاء», or the person swiped it away. */
    static void hide(Context context) {
        SharedPreferences p = prefs(context);
        p.edit().putInt("hiddenPending", p.getInt("pending", 0)).putInt("hiddenRisk", p.getInt("risk", 0))
            .putString("hiddenKey", p.getString("currentKey", "")).apply();
        clear(context);
    }

    static void clear(Context context) {
        NotificationManagerCompat.from(context).cancel(ID);
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        if (jobs != null) jobs.cancel(JOB_ID);
    }

    private static void schedule(Context context) {
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        if (jobs == null || jobs.getPendingJob(JOB_ID) != null) return;
        jobs.schedule(new JobInfo.Builder(JOB_ID, new ComponentName(context, NahjLiveJobService.class))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(15 * 60 * 1000L)
            .build());
    }

    /**
     * Blocking: call off the main thread. Returns true when something waits but the system's notification permission is
     * missing, so the screen can ask for it once.
     */
    static synchronized boolean refresh(Context context) {
        try {
            String cookie = CookieManager.getInstance().getCookie("https://" + MainActivity.APP_LINK_HOST);
            if (!hasSessionCookie(cookie)) { forget(context); return false; }
            HttpURLConnection connection = (HttpURLConnection) new URL("https://" + MainActivity.APP_LINK_HOST + "/api/push/live-state?cap=2").openConnection();
            try {
                connection.setConnectTimeout(15000);
                connection.setReadTimeout(15000);
                connection.setRequestProperty("Cookie", cookie);
                int status = connection.getResponseCode();
                if (status == 401 || status == 403) { forget(context); return false; }
                if (status != 200) return false;
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                try (InputStream in = connection.getInputStream()) {
                    byte[] buffer = new byte[4096];
                    for (int n; (n = in.read(buffer)) > 0; ) bytes.write(buffer, 0, n);
                }
                return apply(context, new JSONObject(bytes.toString("UTF-8")));
            } finally {
                connection.disconnect();
            }
        } catch (Exception error) {
            // Offline or a bad answer: keep what is shown (it times out by itself); the next run reads again.
            Log.w(TAG, "refresh failed: " + error);
            return false;
        }
    }

    /** The session travels as nahj_session, or as __session when a host forwards only that name (a demo box is not a session). */
    static boolean hasSessionCookie(String cookie) {
        if (cookie == null) return false;
        for (String part : cookie.split(";")) {
            String p = part.trim();
            if (p.startsWith("nahj_session=") && p.length() > "nahj_session=".length()) return true;
            if (p.startsWith("__session=") && p.length() > "__session=".length() && !p.startsWith("__session=demo_")) return true;
        }
        return false;
    }

    private static void forget(Context context) {
        prefs(context).edit().remove("account").remove("targetUser").remove("registeredUserId")
            .remove("currentKey").remove("revision").remove("pending").remove("risk")
            .remove("hiddenPending").remove("hiddenRisk").apply();
        clear(context);
    }

    private static boolean apply(Context context, JSONObject answer) {
        SharedPreferences p = prefs(context);
        String account = answer.optString("account");
        if (!account.equals(p.getString("account", ""))) p.edit().putString("account", account).remove("currentKey").remove("revision")
            .remove("pending").remove("risk").remove("hiddenPending").remove("hiddenRisk").apply();
        JSONObject state = answer.optJSONObject("state");
        if (state == null) {
            p.edit().remove("hiddenPending").remove("hiddenRisk").remove("hiddenKey").remove("pending").remove("risk").remove("currentKey").apply();
            clear(context);
            return false;
        }
        int pending = state.optInt("pending"), risk = state.optInt("risk");
        String eventKey = state.optString("eventKeyHash", "");
        if (!eventKey.isEmpty()) p.edit().putString("currentKey", eventKey).apply();
        if (!eventKey.isEmpty() && eventKey.equals(p.getString("hiddenKey", ""))) return false;
        if (!eventKey.isEmpty() && !eventKey.equals(p.getString("hiddenKey", ""))) p.edit().remove("hiddenKey").remove("hiddenPending").remove("hiddenRisk").apply();
        p.edit().putInt("pending", pending).putInt("risk", risk).apply();
        if (NahjLiveLogic.staysHidden(pending, risk, p.getInt("hiddenPending", 0), p.getInt("hiddenRisk", 0))) return false;
        p.edit().remove("hiddenPending").remove("hiddenRisk").apply();
        if (Build.VERSION.SDK_INT >= 33
            && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return true;
        show(context, pending, risk, state.optString("kind"), state.optLong("since", 0), state.optString("moment"), state.optString("stage"), state.optInt("count", pending), state.optInt("others", 0));
        schedule(context);
        return false;
    }

    private static void show(Context context, int pending, int risk, String kind, long since, String moment, String stage, int count, int others) {
        boolean arabic = java.util.Locale.getDefault().getLanguage().equals("ar");
        NotificationManagerCompat manager = NotificationManagerCompat.from(context);
        manager.createNotificationChannel(new NotificationChannelCompat.Builder(CHANNEL, NotificationManagerCompat.IMPORTANCE_LOW)
            .setName(arabic ? "طلبات تنتظر قرارك" : "Approvals waiting for you").build());
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse("https://" + MainActivity.APP_LINK_HOST + "/app"), context, MainActivity.class);
        PendingIntent hide = PendingIntent.getBroadcast(context, 1, new Intent(context, NahjLiveHideReceiver.class).setAction(HIDE), flags);
        Notification publicVersion = new NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_nahj_live)
            .setContentTitle(LivePrivacy.publicTitle("unknown", !arabic))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build();
        NotificationCompat.Builder builder = new NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_nahj_live)
            .setColor(android.graphics.Color.rgb(47, 125, 101))
            .setContentTitle(NahjLiveLogic.momentTitle(moment, count, stage, arabic))
            .setContentText(moment == null || moment.isEmpty() ? NahjLiveLogic.line(risk, kind, arabic) : NahjLiveLogic.momentLine(moment, stage, count, others, arabic))
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
            // On a secure lock screen set to hide content, only the app's name shows.
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setTimeoutAfter(STALE_MS)
            .setDeleteIntent(hide)
            // Third-party approval requests remain ordinary ongoing notifications.
            .addAction(0, arabic ? "راجِع الآن" : "Review now", PendingIntent.getActivity(context, 2, open, flags))
            .addAction(0, arabic ? "إخفاء" : "Hide", hide);
        // The oldest request's age, counting up.
        if (since > 0) builder.setWhen(since).setShowWhen(true).setUsesChronometer(true);
        try {
            manager.notify(ID, builder.build());
        } catch (SecurityException refused) {
            Log.w(TAG, "notification refused: " + refused);
        }
    }

    /** Validate device/account/revision binding locally before rendering a data-only FCM event. */
    static synchronized void applyFcm(Context context, Map<String, String> data) {
        SharedPreferences p = prefs(context);
        LiveFcm.Event event = LiveFcm.parse(data, System.currentTimeMillis());
        if (event == null || !p.getString("registeredUserId", "").equals(p.getString("targetUser", ""))) return;
        String key = p.getString("deviceKey", "");
        try {
            String hash = hex(MessageDigest.getInstance("SHA-256").digest(key.getBytes(java.nio.charset.StandardCharsets.UTF_8)));
            if (key.isEmpty() || !hash.equals(data.get("liveDeviceKeyHash"))) return;
            long revision = Long.parseLong(data.get("liveRevision"));
            if (revision <= p.getLong("revision", 0)) return;
            String current = p.getString("currentKey", "");
            if ("end".equals(event.action)) {
                if (!event.key.equals(current)) return;
                p.edit().putLong("revision", revision).remove("currentKey").apply();
                clear(context);
                return;
            }
            if ("update".equals(event.action) && !event.key.equals(current)) return;
            if (event.key.equals(p.getString("hiddenKey", ""))) { p.edit().putLong("revision", revision).apply(); return; }
            if (!p.getString("hiddenKey", "").isEmpty() && !event.key.equals(p.getString("hiddenKey", ""))) p.edit().remove("hiddenKey").remove("hiddenPending").remove("hiddenRisk").apply();
            p.edit().putLong("revision", revision).putString("currentKey", event.key).apply();
            int pending = number(data, "livePending", 100000), risk = number(data, "liveRisk", 3);
            String moment = data.get("liveKind"), stage = data.get("livePhase");
            int count = number(data, "liveCount", 100000), others = number(data, "liveOthers", 99);
            p.edit().putInt("pending", pending).putInt("risk", risk).apply();
            if (p.getInt("hiddenPending", 0) > 0 && NahjLiveLogic.staysHidden(pending, risk, p.getInt("hiddenPending", 0), p.getInt("hiddenRisk", 0))) return;
            if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return;
            show(context, pending, risk, data.get("liveApprovalKind"), parseLong(data.get("liveSinceAt")), moment, stage, count, others);
            schedule(context);
        } catch (Exception ignored) { /* invalid data is intentionally ignored */ }
    }

    private static int number(Map<String, String> data, String key, int max) {
        try { return Math.max(0, Math.min(max, Integer.parseInt(data.get(key)))); } catch (Exception ignored) { return 0; }
    }
    private static long parseLong(String value) { try { return Long.parseLong(value); } catch (Exception ignored) { return 0; } }
    private static String hex(byte[] bytes) { StringBuilder out = new StringBuilder(); for (byte b : bytes) out.append(String.format(java.util.Locale.ROOT, "%02x", b)); return out.toString(); }
}
