import { Component, type ReactNode } from "react";

/*
 * آخر شبكة أمان للواجهة.
 *
 * بلا حدّ أخطاء كان أي خطأٍ في الرسم يُسقط الشجرة كلها فتبقى الصفحة فارغة — داخل تطبيق
 * Apple تُرى «شاشة بيضاء» بعد رفع ستارة الإطلاق. الآن تُعرض رسالةٌ وزرّ إعادة تحميل،
 * فينصّ النص على ما حدث ويبقى الحلّ بلمسة. لا تُرسل شيئاً ولا تخفي الخطأ عن وحدة التحكم.
 */
type Props = { children: ReactNode };
type State = { failed: boolean };

export function bootErrorCopy(lang: string | null | undefined) {
  return lang === "en"
    ? { title: "Something went wrong while opening NAHJ", body: "Nothing you saved was lost. Reload to try again.", action: "Reload" }
    : { title: "تعذّر فتح نهج", body: "لم يضِع شيء مما حفظته. أعد التحميل للمحاولة مجدداً.", action: "أعد التحميل" };
}

export class BootErrorBoundary extends Component<Props, State> {
  declare props: Readonly<Props>;
  state: State = { failed: false };

  static getDerivedStateFromError(): State {
    return { failed: true };
  }

  componentDidCatch(error: unknown) {
    console.error("[NAHJ] render failed:", error);
  }

  render() {
    if (!this.state.failed) return this.props.children;
    const lang = typeof document === "undefined" ? "ar" : document.documentElement.lang;
    const copy = bootErrorCopy(lang);
    return (
      <div className="boot-gate" role="alert">
        <div style={{ maxWidth: 420, padding: 24, textAlign: "center", display: "grid", gap: 12 }}>
          <h1 style={{ margin: 0 }}>{copy.title}</h1>
          <p style={{ margin: 0 }}>{copy.body}</p>
          <button type="button" className="btn-primary" onClick={() => window.location.reload()}>{copy.action}</button>
        </div>
      </div>
    );
  }
}
