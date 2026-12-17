package kw.edu.nahj.app;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.GregorianCalendar;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * The server's reading (server/widget.ts) and the words said about it, the same as apple/ios/App/Shared/NahjGlance.swift:
 * counts, words from closed lists, a case code and the name of its procedure. No person, no case title, no contact, no
 * amount. No Android types, so the unit tests run it.
 */
final class NahjGlance {
    static final class Item {
        String kind;
        int risk;
        /** Seconds; 0 when unknown. */
        long since;
    }

    boolean english;
    /** False: this account decides nothing. */
    boolean decides;
    int waiting;
    int risk;
    long since;
    final List<Item> items = new ArrayList<>();
    boolean hasWork;
    int open;
    int escalated;
    /** Null when there is no next case. */
    String nextCode;
    String nextLabel;
    String nextState;
    boolean hasHealth;
    int running;
    int stopped;
    boolean paused;
    long pausedAt;

    static NahjGlance parse(JSONObject r) {
        if (r == null || !r.has("english")) return null;
        NahjGlance g = new NahjGlance();
        g.english = r.optBoolean("english");
        JSONObject a = r.optJSONObject("approvals");
        if (a != null) {
            g.decides = true;
            g.waiting = Math.max(0, a.optInt("n"));
            g.risk = a.optInt("risk");
            g.since = a.optLong("since");
            JSONArray list = a.optJSONArray("items");
            for (int i = 0; list != null && i < list.length(); i++) {
                JSONObject o = list.optJSONObject(i);
                if (o == null) continue;
                Item item = new Item();
                item.kind = o.optString("kind");
                item.risk = o.optInt("risk");
                item.since = o.optLong("since");
                g.items.add(item);
            }
        }
        JSONObject w = r.optJSONObject("work");
        if (w != null) {
            g.hasWork = true;
            g.open = Math.max(0, w.optInt("open"));
            g.escalated = Math.max(0, w.optInt("escalated"));
            JSONObject next = w.optJSONObject("next");
            if (next != null) {
                g.nextCode = next.optString("code");
                g.nextLabel = next.optString("label");
                g.nextState = next.optString("state");
            }
        }
        JSONObject h = r.optJSONObject("health");
        if (h != null) {
            g.hasHealth = true;
            g.running = Math.max(0, h.optInt("running"));
            g.stopped = Math.max(0, h.optInt("stopped"));
            g.paused = h.optBoolean("paused");
            g.pausedAt = h.optLong("pausedAt");
        }
        return g;
    }

    private String say(String ar, String en) {
        return english ? en : ar;
    }

    String riskWord(int r) {
        if (r >= 3) return say("حرج", "Critical");
        if (r == 2) return say("عالي", "High");
        if (r == 1) return say("متوسط", "Medium");
        return say("منخفض", "Low");
    }

    String kind(String k) {
        switch (k) {
            case "refund": return say("استرداد", "Refund");
            case "money": return say("إجراء مالي", "Money action");
            case "records": return say("بيانات وسجلات", "Records");
            case "external": return say("إرسال خارجي", "Outbound send");
            case "other": case "": return say("طلب اعتماد", "Approval request");
            default: return k;
        }
    }

    String state(String s) {
        switch (s) {
            case "escalated": return say("مُصعَّد إليك", "Escalated");
            case "waiting_approval": return say("ينتظر اعتماداً", "Awaiting approval");
            case "waiting_documents": return say("ينتظر مستندات", "Awaiting documents");
            case "collecting_data": return say("جمع البيانات", "Collecting data");
            case "queued": return say("في الطابور", "Queued");
            default: return say("قيد التنفيذ", "Running");
        }
    }

    String waitingWords() {
        int n = waiting;
        if (english) return n == 0 ? "Nothing waits for you" : n == 1 ? "1 seal waiting" : n + " seals waiting";
        if (n == 0) return "لا ختم ينتظرك";
        if (n == 1) return "ختم واحد ينتظرك";
        if (n == 2) return "ختمان ينتظرانك";
        return n <= 10 ? n + " أختام تنتظرك" : n + " ختماً ينتظرك";
    }

    String openWords() {
        int n = open;
        if (english) return n == 0 ? "No open cases" : n == 1 ? "1 open case" : n + " open cases";
        if (n == 0) return "لا حالات مفتوحة";
        if (n == 1) return "حالة مفتوحة واحدة";
        if (n == 2) return "حالتان مفتوحتان";
        return n <= 10 ? n + " حالات مفتوحة" : n + " حالة مفتوحة";
    }

    /** The next case's state, else how many are open. */
    String nextWords() {
        return nextState != null ? state(nextState) : openWords();
    }

    String healthWords() {
        if (paused) return say("الإيقاف الطارئ فعّال", "Emergency stop on");
        if (stopped > 0) return say("بعض المهارات موقوفة", "Some skills stopped");
        if (running == 0) return say("لا مهارات عاملة بعد", "No running skills yet");
        return say("الأتمتة تعمل", "Automation is running");
    }

    /** «14:05», «أمس 14:05» or «15/12»: a fixed moment, so a widget drawn once never goes wrong with time. */
    static String stamp(long at, long now, boolean english, TimeZone zone) {
        long days = Math.round((midnight(now, zone) - midnight(at, zone)) / 86_400_000d);
        SimpleDateFormat format = new SimpleDateFormat(days <= 1 ? "H:mm" : "d/M", Locale.US);
        format.setTimeZone(zone);
        String text = format.format(new Date(at));
        return days == 1 ? (english ? "Yesterday " : "أمس ") + text : text;
    }

    private static long midnight(long at, TimeZone zone) {
        Calendar c = new GregorianCalendar(zone, Locale.US);
        c.setTimeInMillis(at);
        c.set(Calendar.HOUR_OF_DAY, 0);
        c.set(Calendar.MINUTE, 0);
        c.set(Calendar.SECOND, 0);
        c.set(Calendar.MILLISECOND, 0);
        return c.getTimeInMillis();
    }
}
