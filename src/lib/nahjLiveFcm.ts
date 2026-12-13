import { Capacitor, registerPlugin } from "@capacitor/core";
import { ApiError, api } from "./api";

type Registration = { token?: string; deviceId?: string; registrationId?: string; deviceKey?: string; registeredToken?: string; registeredUserId?: string };
type NativeLiveFcm = {
  registration(): Promise<Registration>;
  markRegistered(options: { token: string; deviceKey: string; userId: string }): Promise<{ stored: boolean }>;
  setActiveUser(options: { userId: string }): Promise<void>;
  clear(options?: { preserveUser?: boolean; preserveBinding?: boolean }): Promise<void>;
  rotateRegistration(): Promise<void>;
};
const native = registerPlugin<NativeLiveFcm>("NahjLiveFcm");
const allowed = new Set(["admin", "owner", "manager", "operator"]);

async function revoke(token: string, deviceId: string, registrationId: string): Promise<boolean> {
  if (token.length < 80 || !/^[a-f0-9]{32}$/.test(deviceId) || !/^[a-f0-9]{32}$/.test(registrationId)) return true;
  try {
    const response = await fetch("/api/live/android-token/remove", { method: "POST", credentials: "same-origin", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ fcmToken: token, deviceId, registrationId }) });
    return response.ok;
  } catch { return false; }
}

/** Keep the FCM token bound to the authenticated NAHJ account, and register only after Android grants notifications. */
export async function syncNahjAndroidLive(userId: string | null, role: string | null) {
  if (!Capacitor.isNativePlatform() || Capacitor.getPlatform() !== "android") return;
  if (!userId || !role || !allowed.has(role)) {
    const state = await native.registration().catch(() => ({} as Registration));
    const tokens = new Set([state.registeredToken || "", state.token || ""].filter(Boolean));
    const removals = await Promise.all([...tokens].map(token => revoke(token, state.deviceId || "", state.registrationId || "")));
    const removed = removals.every(Boolean);
    await native.clear({ preserveBinding: !removed }).catch(() => undefined);
    return;
  }
  await native.setActiveUser({ userId });
  let state = await native.registration().catch(() => ({} as Registration));
  if (!state.token || !state.deviceId || !state.registrationId) return;
  if (state.registeredToken && state.registeredToken !== state.token) {
    const removed = await revoke(state.registeredToken, state.deviceId, state.registrationId);
    if (!removed) return;
  }
  let result: { success: boolean; deviceKey?: string };
  try {
    result = await api<{ success: boolean; deviceKey?: string }>("/push/android-token", { method: "POST", body: JSON.stringify({
      fcmToken: state.token, deviceId: state.deviceId, registrationId: state.registrationId, deviceKey: state.deviceKey || "",
    }) });
  } catch (error) {
    const payload = error instanceof ApiError && error.payload && typeof error.payload === "object" ? error.payload as { code?: unknown } : null;
    if (!(error instanceof ApiError) || error.status !== 409 || payload?.code !== "REVOKED") throw error;
    await native.rotateRegistration();
    const fresh = await native.registration();
    if (!fresh.token || !fresh.deviceId || !fresh.registrationId) return;
    result = await api<{ success: boolean; deviceKey?: string }>("/push/android-token", { method: "POST", body: JSON.stringify({
      fcmToken: fresh.token, deviceId: fresh.deviceId, registrationId: fresh.registrationId, deviceKey: "",
    }) });
    state = fresh;
  }
  if (result.success && result.deviceKey) await native.markRegistered({ token: state.token, deviceKey: result.deviceKey, userId });
}
