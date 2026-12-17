package kw.edu.nahj.app;

import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.view.View;
import android.widget.RemoteViews;
import java.util.Locale;
import java.util.TimeZone;
import kw.edu.glancekit.GlanceApp;
import kw.edu.glancekit.GlanceLimits;
import kw.edu.glancekit.GlanceState;
import kw.edu.glancekit.GlanceWidgetProvider;
import org.json.JSONObject;

/**
 * This app's half of GlanceKit: the iPhone's three questions (what waits for my decision, what is my work, is the
 * automation well) on the same blue glass. A tap only opens the app; nothing is decided from a widget.
 */
public final class NahjGlanceApp implements GlanceApp {
    private static final int WIDE_DP = 220;
    private static final int TALL_DP = 250;
    private static final int[] ROWS = {R.id.gw_row1, R.id.gw_row2, R.id.gw_row3, R.id.gw_row4};

    @Override public String baseUrl() { return "https://" + MainActivity.APP_LINK_HOST; }
    @Override public String apiPath() { return "/api/widget"; }
    /** As the iPhone: dimmed after an hour, no numbers after three. */
    @Override public GlanceLimits limits() { return new GlanceLimits(60, 180); }
    /** Every reading ages: «nothing waits» read yesterday is not an answer. */
    @Override public boolean isActive(JSONObject reading) { return true; }
    @Override public long[] moments(JSONObject reading, long now) { return new long[0]; }

    @Override
    @SuppressWarnings("unchecked")
    public Class<? extends GlanceWidgetProvider>[] providers() {
        return new Class[] {NahjApprovalsWidget.class, NahjNowWidget.class, NahjHealthWidget.class};
    }

    @Override
    public RemoteViews render(Context context, Class<? extends GlanceWidgetProvider> provider, int widthDp, int heightDp, GlanceState state) {
        NahjGlance g = NahjGlance.parse(state.reading);
        boolean english = g != null ? g.english : !"ar".equals(Locale.getDefault().getLanguage());
        if (state.locked || g == null) return calm(context, english, state);
        // What a launcher has not measured yet is drawn as the smallest placed size.
        int width = widthDp > 0 ? widthDp : 160, height = heightDp > 0 ? heightDp : 150;
        boolean wide = width >= WIDE_DP, low = height < 140, old = state.kind == GlanceState.Kind.OLD;
        String time = (english ? "Updated " : "آخر تحديث ") + NahjGlance.stamp(state.checkedAt, System.currentTimeMillis(), english, TimeZone.getDefault());
        if (provider == NahjApprovalsWidget.class) {
            return g.decides ? approvals(context, g, wide, height >= TALL_DP, low, old, time)
                : message(context, english, english ? "Not yours to decide" : "القرار ليس من دورك");
        }
        if (provider == NahjHealthWidget.class && g.hasHealth) return health(context, g, wide, low, old, time);
        // A health widget with no health says what it does know, never a blank.
        if (g.hasWork) return work(context, g, wide, width, low, old, time);
        return message(context, english, english ? "Open NAHJ" : "افتح نهج");
    }

    private RemoteViews approvals(Context context, NahjGlance g, boolean wide, boolean tall, boolean low, boolean old, String time) {
        RemoteViews views = base(context, wide ? (old ? R.layout.widget_nahj_approvals_wide_old : R.layout.widget_nahj_approvals_wide)
            : (old ? R.layout.widget_nahj_approvals_old : R.layout.widget_nahj_approvals), g.english);
        views.setTextViewText(R.id.gw_title, g.english ? "Approvals" : "الاعتمادات");
        int seal = g.waiting == 0 ? R.id.gw_art_accent : g.risk >= 2 ? R.id.gw_art_rose : R.id.gw_art_brass;
        show(views, seal, NahjArt.seal(context, g.waiting, g.risk));
        views.setImageViewBitmap(R.id.gw_count, NahjArt.count(context, g.waiting));
        String since = g.since > 0 && g.waiting > 0
            ? (g.english ? "Oldest since " : "الأقدم منذ ") + NahjGlance.stamp(g.since * 1000, System.currentTimeMillis(), g.english, TimeZone.getDefault()) : "";
        String top = g.waiting == 0 ? "" : (g.english ? "Top risk: " : "أعلى خطورة: ") + g.riskWord(g.risk);
        if (wide) {
            views.setTextViewText(R.id.gw_headline, g.waitingWords());
            line(views, g.waiting == 0 ? 0 : g.risk >= 2 ? R.id.gw_line_rose : R.id.gw_line_brass, top);
            text(views, R.id.gw_support, low ? "" : since);
            for (int i = 0; i < ROWS.length; i++) {
                NahjGlance.Item item = tall && i < g.items.size() ? g.items.get(i) : null;
                text(views, ROWS[i], item == null ? "" : g.kind(item.kind) + " · " + g.riskWord(item.risk));
            }
        } else {
            line(views, g.waiting == 0 ? R.id.gw_line_ink : g.risk >= 2 ? R.id.gw_line_rose : R.id.gw_line_brass,
                g.waiting == 0 ? g.waitingWords() : g.riskWord(g.risk));
        }
        return finish(context, views, time, g.waitingWords() + ". " + top + ". " + since);
    }

    private RemoteViews work(Context context, NahjGlance g, boolean wide, int width, boolean low, boolean old, String time) {
        RemoteViews views = base(context, old ? R.layout.widget_nahj_work_old : R.layout.widget_nahj_work, g.english);
        views.setTextViewText(R.id.gw_title, g.english ? "My work" : "عملي اليوم");
        boolean urgent = "escalated".equals(g.nextState);
        views.setImageViewBitmap(R.id.gw_art_accent, NahjArt.route(context, width - 24, low ? 26 : 40, g.open, !g.english, false));
        show(views, urgent ? R.id.gw_art_rose : R.id.gw_art_head, NahjArt.route(context, width - 24, low ? 26 : 40, g.open, !g.english, true));
        line(views, urgent ? R.id.gw_line_rose : R.id.gw_line_ink, g.nextWords());
        String name = g.nextState == null ? "" : g.nextLabel.isEmpty() ? g.nextCode : wide && !g.nextCode.isEmpty() ? g.nextLabel + " · " + g.nextCode : g.nextLabel;
        text(views, R.id.gw_support, name);
        // Without a next case the headline already is the count.
        text(views, R.id.gw_counts, g.nextState == null || low ? "" : g.openWords());
        return finish(context, views, time, g.nextWords() + ". " + name + ". " + g.openWords());
    }

    private RemoteViews health(Context context, NahjGlance g, boolean wide, boolean low, boolean old, String time) {
        RemoteViews views = base(context, wide ? (old ? R.layout.widget_nahj_health_wide_old : R.layout.widget_nahj_health_wide)
            : (old ? R.layout.widget_nahj_health_old : R.layout.widget_nahj_health), g.english);
        views.setTextViewText(R.id.gw_title, g.english ? "Automation" : "الأتمتة");
        if (g.paused) {
            show(views, R.id.gw_art_rose, NahjArt.ring(context, g.running, g.stopped, NahjArt.Arcs.PAUSED));
        } else {
            show(views, R.id.gw_art_accent, NahjArt.ring(context, g.running, g.stopped, NahjArt.Arcs.RUNNING));
            show(views, R.id.gw_art_brass, NahjArt.ring(context, g.running, g.stopped, NahjArt.Arcs.STOPPED));
        }
        int tint = g.paused ? R.id.gw_line_rose : g.stopped > 0 ? R.id.gw_line_brass : R.id.gw_line_ink;
        String since = g.paused && g.pausedAt > 0 ? (g.english ? "Since " : "منذ ")
            + NahjGlance.stamp(g.pausedAt * 1000, System.currentTimeMillis(), g.english, TimeZone.getDefault()) : "";
        String counts = (g.english ? "Running " : "عاملة ") + g.running + " · " + (g.english ? "stopped " : "موقوفة ") + g.stopped;
        line(views, tint, g.healthWords());
        if (wide) {
            text(views, R.id.gw_support, since);
            text(views, R.id.gw_counts, low && !since.isEmpty() ? "" : counts);
        }
        return finish(context, views, time, g.healthWords() + ". " + since + ". " + counts);
    }

    private static RemoteViews finish(Context context, RemoteViews views, String time, String spoken) {
        views.setTextViewText(R.id.gw_time, time);
        views.setContentDescription(android.R.id.background, spoken + " " + time);
        views.setOnClickPendingIntent(android.R.id.background, open(context));
        return views;
    }

    private static void show(RemoteViews views, int id, android.graphics.Bitmap bitmap) {
        views.setImageViewBitmap(id, bitmap);
        views.setViewVisibility(id, View.VISIBLE);
    }

    private static void text(RemoteViews views, int id, String value) {
        views.setTextViewText(id, value);
        views.setViewVisibility(id, value.isEmpty() ? View.GONE : View.VISIBLE);
    }

    /** The headline or risk line in one of its colours: each colour is its own view, so day and night follow the launcher. */
    private static void line(RemoteViews views, int id, String value) {
        if (id != 0) text(views, id, value);
    }

    private static RemoteViews base(Context context, int layout, boolean english) {
        RemoteViews views = new RemoteViews(context.getPackageName(), layout);
        views.setInt(android.R.id.background, "setLayoutDirection", english ? View.LAYOUT_DIRECTION_LTR : View.LAYOUT_DIRECTION_RTL);
        return views;
    }

    private static RemoteViews message(Context context, boolean english, String words) {
        RemoteViews views = base(context, R.layout.widget_nahj_calm, english);
        views.setImageViewBitmap(R.id.gw_art_accent, NahjArt.seal(context, 1, 0));
        views.setTextViewText(R.id.gw_words, words);
        views.setOnClickPendingIntent(android.R.id.background, open(context));
        return views;
    }

    /** Signed out, nothing yet, too old, or on a lock screen: a sentence, and no number. */
    private RemoteViews calm(Context context, boolean english, GlanceState state) {
        String words;
        if (state.locked) words = english ? "Open NAHJ" : "افتح نهج";
        else if (state.kind == GlanceState.Kind.SIGNED_OUT) words = english ? "Sign in to NAHJ" : "سجّل دخولك في نهج";
        else if (state.kind == GlanceState.Kind.EXPIRED) words = english ? "Open NAHJ to refresh" : "افتح نهج للتحديث";
        else words = english ? "Nothing to show yet" : "لا شيء يُعرض بعد";
        return message(context, english, words);
    }

    /** Just the app. */
    private static PendingIntent open(Context context) {
        Intent intent = new Intent(context, MainActivity.class).setAction(Intent.ACTION_MAIN);
        return PendingIntent.getActivity(context, 40, intent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }
}
