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
            default: return "";
        }
    }

    /** Swiped away or hidden: it returns only when more is waiting than then, or something riskier. */
    static boolean staysHidden(int pending, int risk, int hiddenPending, int hiddenRisk) {
        return hiddenPending > 0 && pending <= hiddenPending && risk <= hiddenRisk;
    }
}
