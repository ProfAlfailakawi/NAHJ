import { Capacitor, registerPlugin } from "@capacitor/core";
import { api } from "./api";

type Registration = { token?: string; deviceId?: string; registrationId?: string; deviceKey?: string; registeredToken?: string; registeredUserId?: string };
type NativeLiveFcm = {
  registration(): Promise<Registration>;
  markRegistered(options: { token: string; deviceKey: string; userId: string }): Promise<{ stored: boolean }>;
  setActiveUser(options: { userId: string }): Promise<void>;
  clear(options?: { preserveUser?: boolean }): Promise<void>;
};
const native = registerPlugin<NativeLiveFcm>("NahjLiveFcm");
const allowed = new Set(["admin", "owner", "manager", "operator"]);

async function revoke(token: string, deviceId: string, registrationId: string) {
  if (token.length < 80 || !/^[a-f0-9]{32}$/.test(deviceId) || !/^[a-f0-9]{32}$/.test(registrationId)) return;
  try {
    await fetch("/api/live/android-token/remove", { method: "POST", credentials: "same-origin", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ fcmToken: token, deviceId, registrationId }) });
  } catch { /* Local binding is cleared regardless; stale events fail native account/key checks. */ }
}

/** Keep the FCM token bound to the authenticated NAHJ account, and register only after Android grants notifications. */
export async function syncNahjAndroidLive(userId: string | null, role: string | null) {
  if (!Capacitor.isNativePlatform() || Capacitor.getPlatform() !== "android") return;
  if (!userId || !role || !allowed.has(role)) {
    const state = await native.registration().catch(() => ({} as Registration));
    await revoke(state.registeredToken || "", state.deviceId || "", state.registrationId || "");
    await native.clear().catch(() => undefined);
    return;
  }
  await native.setActiveUser({ userId });
  const state = await native.registration().catch(() => ({} as Registration));
  if (!state.token || !state.deviceId || !state.registrationId) return;
  const result = await api<{ success: boolean; deviceKey?: string }>("/push/android-token", { method: "POST", body: JSON.stringify({
    fcmToken: state.token, deviceId: state.deviceId, registrationId: state.registrationId, deviceKey: state.deviceKey || "",
  }) });
  if (result.success && result.deviceKey) await native.markRegistered({ token: state.token, deviceKey: result.deviceKey, userId });
}
