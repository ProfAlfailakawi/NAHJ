import { createHash } from "node:crypto";
import { getFirebaseStatus } from "./firebase.ts";
import type { LiveState } from "./liveApprovals.ts";

export type NahjAndroidAction = "start" | "update" | "end";
export type NahjLiveData = Record<string, string>;
export interface NahjFcmSender {
  configured(): boolean;
  send(token: string, data: NahjLiveData, highPriority?: boolean, collapseKey?: string): Promise<{ ok: boolean; gone?: boolean; reason?: string }>;
}

const MOMENTS = new Set(["emergency", "approvals", "escalated", "connector", "training", "request", "teaching"]);
const APPROVAL_KINDS = new Set(["refund", "money", "records", "external", "other"]);
const STAGES = new Set(["waiting", "resumed", "approved", "rejected"]);
const ACTIONS = new Set(["start", "update", "end"]);
const number = (value: unknown, max: number) => String(Math.max(0, Math.min(max, Math.floor(Number(value) || 0))));
export const hashedNahjEventKey = (key: unknown) => createHash("sha256").update(String(key ?? "")).digest("hex");
export const validNahjFcmToken = (value: unknown): value is string => typeof value === "string" && value.length >= 80 && value.length <= 4096 && /^[A-Za-z0-9_:-]+$/.test(value);

/** Fixed data-only allowlist. Database event keys and all human-entered text stay on the server. */
export function nahjLiveFcmData(action: NahjAndroidAction, state: LiveState, eventKey: unknown, deviceHash: unknown, expiresAt: number, revision: number): NahjLiveData | null {
  const key = String(eventKey ?? ""), binding = String(deviceHash ?? "");
  const moment = state.moment || "approvals", approvalKind = state.kind || "other", stage = state.stage || "waiting";
  if (!ACTIONS.has(action) || !MOMENTS.has(moment) || !APPROVAL_KINDS.has(approvalKind) || !STAGES.has(stage)
      || !/^[a-f0-9]{64}$/.test(key) || !/^[a-f0-9]{64}$/.test(binding)
      || !Number.isSafeInteger(revision) || revision < 1 || !Number.isFinite(expiresAt) || expiresAt < 0) return null;
  return {
    liveVersion: "1", liveAction: action, liveKind: moment, liveApprovalKind: approvalKind, livePhase: stage,
    liveKey: key, liveDeviceKeyHash: binding, liveExpiresAt: String(Math.floor(expiresAt)), liveRevision: String(revision),
    livePending: number(state.pending, 100000), liveRisk: number(state.risk, 3), liveCount: number(state.n ?? state.pending, 100000),
    liveOthers: number(state.others, 100), liveSinceAt: state.since === undefined ? "" : String(Math.floor((state.since + 978307200) * 1000)),
  };
}

export function createNahjFcmSender(options: { enabled?: () => boolean; projectId?: () => string; token?: () => Promise<string>; fetcher?: typeof fetch } = {}): NahjFcmSender {
  const enabled = options.enabled ?? (() => process.env.NAHJ_ANDROID_LIVE_FCM === "1");
  const projectId = options.projectId ?? (() => process.env.FCM_PROJECT_ID?.trim() || getFirebaseStatus().projectId || "");
  const fetcher = options.fetcher ?? fetch;
  const accessToken = options.token ?? (async () => {
    const response = await fetcher("http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token", {
      headers: { "Metadata-Flavor": "Google" }, signal: AbortSignal.timeout(4000),
    });
    if (!response.ok) throw new Error("FCM_METADATA_TOKEN_FAILED");
    const result = await response.json() as { access_token?: string };
    if (!result.access_token) throw new Error("FCM_METADATA_TOKEN_MISSING");
    return result.access_token;
  });
  return {
    configured: () => enabled() && Boolean(projectId()),
    async send(token, data, highPriority = true, collapseKey = "nahj-live") {
      if (!enabled()) return { ok: false, reason: "FCM_DISABLED" };
      if (!validNahjFcmToken(token)) return { ok: false, gone: true, reason: "FCM_TOKEN_INVALID" };
      const project = projectId();
      if (!project) return { ok: false, reason: "FCM_PROJECT_UNCONFIGURED" };
      try {
        const response = await fetcher(`https://fcm.googleapis.com/v1/projects/${encodeURIComponent(project)}/messages:send`, {
          method: "POST", headers: { authorization: `Bearer ${await accessToken()}`, "content-type": "application/json" },
          body: JSON.stringify({ message: { token, data, android: { priority: highPriority ? "high" : "normal", ttl: "900s", collapse_key: collapseKey } } }),
          signal: AbortSignal.timeout(12000),
        });
        return response.ok ? { ok: true } : { ok: false, gone: response.status === 404 || response.status === 410, reason: `FCM_${response.status}` };
      } catch (error) { return { ok: false, reason: error instanceof Error ? error.name : "FCM_SEND_FAILED" }; }
    },
  };
}

/**
 * The Android Home Screen widgets' nudge: «something may have changed», with no content. Not the approvals card, so it does
 * not wait for NAHJ_ANDROID_LIVE_FCM; NAHJ_WIDGET_PUSH_OFF stops it (server/widget.ts). FCM costs nothing.
 */
export function createNahjGlanceFcmSender(options: Parameters<typeof createNahjFcmSender>[0] = {}) {
  const fcm = createNahjFcmSender({ ...options, enabled: () => true });
  return async (token: string) => {
    const result = await fcm.send(token, { glance: "1" }, false, "glance");
    const reason = result.reason === "FCM_PROJECT_UNCONFIGURED" ? "FCM_NOT_CONFIGURED" : result.reason;
    return { sent: result.ok, dead: result.gone, reason };
  };
}
