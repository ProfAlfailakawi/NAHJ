import { Capacitor, registerPlugin } from "@capacitor/core";

/**
 * The page's side of the Android Home Screen widgets (google/android/GlanceKit). The native half makes the key, sends it
 * to /api/widget/enroll with this WebView's session cookie, and never hands it to the page.
 */
export type GlancePlugin = {
  enroll(options: { owner: string; proof: Record<string, string>; headers: Record<string, string> }): Promise<void>;
  clear(): Promise<void>;
};
const native = registerPlugin<GlancePlugin>("Glance");
const READERS = new Set(["owner", "admin", "manager", "operator", "viewer"]);

const androidGlance = (): GlancePlugin | null =>
  Capacitor.isNativePlatform() && Capacitor.getPlatform() === "android" ? native : null;

/** `account` null: signed out or in the demo. A change of role is a change of owner, so the old reading goes at once. */
export async function syncNahjGlance(account: string | null, role: string | null, lang: string, csrf: string, glance = androidGlance()) {
  if (!glance) return;
  try {
    if (!account || !role || !READERS.has(role)) await glance.clear();
    else await glance.enroll({ owner: `${account}|${role}`, proof: { language: lang === "en" ? "en" : "ar" }, headers: { "X-CSRF-Token": csrf } });
  } catch {
    /* An app build without the plugin, or a page that is not the app's own site: nothing to do. */
  }
}

/** Now, and again on every return to the app: a widget placed meanwhile gets its key, and the key is renewed weekly. */
export function watchNahjGlance(sync: () => void): () => void {
  sync();
  if (typeof document === "undefined") return () => {};
  const again = () => { if (document.visibilityState === "visible") sync(); };
  document.addEventListener("visibilitychange", again);
  return () => document.removeEventListener("visibilitychange", again);
}
