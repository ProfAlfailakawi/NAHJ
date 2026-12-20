import { randomBytes } from "node:crypto";
import type { NextFunction, Request, Response } from "express";

/*
 * سياسة أمان المحتوى (CSP).
 *
 * كانت غائبة عمداً خشية كسر التضمين في مضيف AI Studio وإعادة التحميل الحيّ.
 * والحلّ ليس غيابها بل ضبطها: تُرسل في الإنتاج وحده (خادم Vite للتطوير يحقن
 * سكربتات مضمَّنة للتحميل الحيّ، وتضمين خادم التطوير يبقى كما هو).
 * وفي الإنتاج لا تُعرض الصفحة داخل إطار إلا في صفحة من أصلها نفسه:
 * `frame-ancestors 'self'`، ومعها `X-Frame-Options: SAMEORIGIN` للمتصفحات التي
 * لا تعرف الأولى. لا موقع يعرض نهج في إطار، والواجهة لا تحتاج أن تكون داخل إطار.
 * السكربتات المضمَّنة في الصفحات العامة تُعلَّم بـnonce لكل طلب، فلا
 * حاجة إلى 'unsafe-inline' للسكربت. والأنماط المضمَّنة مسموحة: الواجهة تضبط
 * متغيّرات CSS عبر `style=` في مواضع كثيرة.
 */
export function buildCsp(nonce: string): string {
  return [
    "default-src 'self'",
    `script-src 'self' 'nonce-${nonce}'`,
    /* العناصر <style> تحمل nonce الطلب؛ ولا 'unsafe-inline' لها. */
    `style-src 'self' 'nonce-${nonce}'`,
    /* سمات style="" في صفحات الخادم (متغيّرات CSS كـ --accent) تحتاج هذا وحده؛ لا يفتح عناصر <style>. */
    "style-src-attr 'unsafe-inline'",
    "font-src 'self' data:",
    "img-src 'self' data: blob: https:",
    // orbitq8.web.app: وجهة حساس أوربت الوحيدة (إرسال أخطاء المتصفح المجهولة). لا يُقرأ منها شيء.
    "connect-src 'self' https://orbitq8.web.app",
    "media-src 'self' blob:",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self' https:",
    "frame-ancestors 'self'",
  ].join("; ");
}

/** يضيف nonce إلى كل `<script>` في صفحة HTML لا تحمله. */
export function nonceScripts(html: string, nonce: string): string {
  return html
    .replace(/<script(?![^>]*\bnonce=)/gi, `<script nonce="${nonce}"`)
    .replace(/<style(?![^>]*\bnonce=)/gi, `<style nonce="${nonce}"`);
}

export const cspEnabled = () => process.env.NODE_ENV === "production" || process.env.NAHJ_FORCE_CSP === "true";

export function cspMiddleware() {
  return (_req: Request, res: Response, next: NextFunction) => {
    if (!cspEnabled()) return next();
    const nonce = randomBytes(16).toString("base64");
    res.locals.cspNonce = nonce;
    res.setHeader("Content-Security-Policy", buildCsp(nonce));
    res.setHeader("X-Frame-Options", "SAMEORIGIN");
    const send = res.send.bind(res);
    res.send = ((body?: unknown) => {
      if (typeof body === "string" && /^\s*<(!doctype html|html)/i.test(body)) body = nonceScripts(body, nonce);
      return send(body as never);
    }) as typeof res.send;
    next();
  };
}

/*
 * Permissions-Policy: ما لا تحتاجه الواجهة مغلق. الميكروفون مسموحٌ لأصل نهج وحده — الإملاء
 * الصوتي (src/lib/dictation.ts، TeachThread). لا كاميرا ولا موقع ولا Payment Request: الدفع
 * يجري في صفحة البوابة بعد التحويل إليها، لا في إطارٍ هنا.
 */
export const PERMISSIONS_POLICY = "camera=(), microphone=(self), geolocation=(), payment=(), usb=(), browsing-topics=()";
