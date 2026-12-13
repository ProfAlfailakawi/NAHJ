package kw.edu.nahj.app;

/**
 * Pure decisions for the approvals notification (Android's counterpart of the iPhone Live Activity). No Android types,
 * so the unit tests run it. A count, a risk level and its general kind only: no title, no name, no amount.
 */
final class NahjLiveLogic {

    private NahjLiveLogic() {}

    static String title(int pending, boolean arabic) {
        return arabic ? "بانتظارك أنت: " + pending : "Waiting for you: " + pending;
    }

    static String momentTitle(String moment, int count, String stage, boolean arabic) {
        String text;
        switch (moment == null ? "" : moment) {
            case "emergency": text = arabic ? "إيقاف طارئ" : "Emergency pause"; break;
            case "approvals": text = arabic ? "طلبات تنتظر قرارك" : "Approvals waiting"; break;
            case "escalated": text = arabic ? "تصعيد يحتاج مراجعتك" : "Escalation to review"; break;
            case "connector": text = arabic ? "اتصال يحتاج متابعة" : "Connection needs attention"; break;
            case "training": text = arabic ? "جلسة تدريب" : "Training session"; break;
            case "request": text = arabic ? "طلب ينتظر" : "Request waiting"; break;
            case "teaching": text = arabic ? "تعليم مستمر" : "Teaching in progress"; break;
            default: return title(Math.max(0, count), arabic);
        }
        if ("approved".equals(stage)) return arabic ? "اكتمل القرار" : "Decision complete";
        if ("rejected".equals(stage)) return arabic ? "رُفض الطلب" : "Request declined";
        return count > 1 ? text + (arabic ? " · " + count : " · " + count) : text;
    }

    static String momentLine(String moment, String stage, int count, int others, boolean arabic) {
        String phase;
        if ("approved".equals(stage)) phase = arabic ? "تمت الموافقة" : "Approved";
        else if ("rejected".equals(stage)) phase = arabic ? "تم الرفض" : "Declined";
        else if ("resumed".equals(stage)) phase = arabic ? "استؤنف" : "Resumed";
        else phase = arabic ? "جارٍ" : "In progress";
        String kind = kindWord(moment, arabic);
        String line = kind.isEmpty() ? phase : kind + " · " + phase;
        return others > 0 ? line + (arabic ? " · و" + others + " غيرها" : " · +" + others + " more") : line;
    }

    static String line(int risk, String kind, boolean arabic) {
        String[] ar = { "خطورة منخفضة", "خطورة متوسطة", "خطورة عالية", "خطورة حرجة" };
        String[] en = { "Low risk", "Medium risk", "High risk", "Critical risk" };
        String level = (arabic ? ar : en)[Math.max(0, Math.min(3, risk))];
        String word = kindWord(kind, arabic);
        return word.isEmpty() ? level : level + " · " + word;
    }

    private static String kindWord(String kind, boolean arabic) {
        if (kind == null) return "";
        switch (kind) {
            case "refund": return arabic ? "استرداد مالي" : "Refund";
            case "money": return arabic ? "إجراء مالي" : "Financial action";
            case "records": return arabic ? "بيانات وملفات" : "Records";
            case "external": return arabic ? "إرسال خارجي" : "Outbound message";
            case "other": return arabic ? "إجراء تشغيلي" : "Operation";
            case "emergency": return arabic ? "إيقاف طارئ" : "Emergency";
            case "approvals": return arabic ? "اعتمادات" : "Approvals";
            case "escalated": return arabic ? "تصعيد" : "Escalation";
            case "connector": return arabic ? "اتصال" : "Connection";
            case "training": return arabic ? "تدريب" : "Training";
            case "request": return arabic ? "طلب" : "Request";
            case "teaching": return arabic ? "تعليم" : "Teaching";
            default: return "";
        }
    }

    /** Swiped away or hidden: it returns only when more is waiting than then, or something riskier. */
    static boolean staysHidden(int pending, int risk, int hiddenPending, int hiddenRisk) {
        return hiddenPending > 0 && pending <= hiddenPending && risk <= hiddenRisk;
    }
}
