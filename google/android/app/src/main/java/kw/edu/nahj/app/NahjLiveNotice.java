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
import kw.edu.livekit.LivePrivacy;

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
        p.edit().putInt("hiddenPending", p.getInt("pending", 0)).putInt("hiddenRisk", p.getInt("risk", 0)).apply();
        clear(context);
    }

    private static void clear(Context context) {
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
            HttpURLConnection connection = (HttpURLConnection) new URL("https://" + MainActivity.APP_LINK_HOST + "/api/push/live-state").openConnection();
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
        prefs(context).edit().clear().apply();
        clear(context);
    }

    private static boolean apply(Context context, JSONObject answer) {
        SharedPreferences p = prefs(context);
        String account = answer.optString("account");
        if (!account.equals(p.getString("account", ""))) p.edit().clear().putString("account", account).apply();
        JSONObject state = answer.optJSONObject("state");
        if (state == null) {
            p.edit().remove("hiddenPending").remove("hiddenRisk").remove("pending").remove("risk").apply();
            clear(context);
            return false;
        }
        int pending = state.optInt("pending"), risk = state.optInt("risk");
        p.edit().putInt("pending", pending).putInt("risk", risk).apply();
        if (NahjLiveLogic.staysHidden(pending, risk, p.getInt("hiddenPending", 0), p.getInt("hiddenRisk", 0))) return false;
        p.edit().remove("hiddenPending").remove("hiddenRisk").apply();
        if (Build.VERSION.SDK_INT >= 33
            && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return true;
        show(context, pending, risk, state.optString("kind"), state.optLong("since", 0));
        schedule(context);
        return false;
    }

    private static void show(Context context, int pending, int risk, String kind, long since) {
        boolean arabic = java.util.Locale.getDefault().getLanguage().equals("ar");
        NotificationManagerCompat manager = NotificationManagerCompat.from(context);
        manager.createNotificationChannel(new NotificationChannelCompat.Builder(CHANNEL, NotificationManagerCompat.IMPORTANCE_LOW)
            .setName(arabic ? "طلبات تنتظر قرارك" : "Approvals waiting for you").build());
        int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
        Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse("https://" + MainActivity.APP_LINK_HOST + "/app"), context, MainActivity.class);
        PendingIntent hide = PendingIntent.getBroadcast(context, 1, new Intent(context, NahjLiveHideReceiver.class).setAction(HIDE), flags);
        Notification publicVersion = new NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher_foreground)
            .setContentTitle(LivePrivacy.publicTitle("unknown", !arabic))
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build();
        NotificationCompat.Builder builder = new NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher_foreground)
            .setContentTitle(NahjLiveLogic.title(pending, arabic))
            .setContentText(NahjLiveLogic.line(risk, kind, arabic))
            .setContentIntent(PendingIntent.getActivity(context, 0, open, flags))
            // On a secure lock screen set to hide content, only the app's name shows.
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setTimeoutAfter(STALE_MS)
            .setDeleteIntent(hide)
            // Android 16 Live Updates where the system grants it; an ordinary ongoing notification elsewhere.
            .setRequestPromotedOngoing(true)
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
}
