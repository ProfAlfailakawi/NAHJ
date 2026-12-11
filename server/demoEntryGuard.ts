import type { NextFunction, Request, Response } from "express";
import { resolveSession } from "./auth.ts";

/*
 * `__session` carries both the real session copy (auth.ts) and the demo sandbox id (server.ts). Entering the demo
 * writes that cookie, so for someone with a live real session it would sign them out: a link from another site to
 * /try/clinic could do it to the owner. A signed-in visitor is therefore never given a demo box; they sign out first.
 * Signed-out visitors (including ones holding a stale or expired cookie) pass through untouched.
 */
export function demoEntryGuard(req: Request, res: Response, next: NextFunction) {
  if (!resolveSession(req)) { next(); return; }
  if (req.method === "GET") { res.redirect(302, "/app"); return; }
  res.status(409).json({ error: "أنت مسجَّل الدخول. سجّل الخروج أولاً لتجرّب البيئة التجريبية.", code: "SIGNED_IN" });
}
