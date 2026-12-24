/*
 * المنطقة الزمنية.
 *
 * أوقات سجلّ التدقيق وحالات العمل تُكتب من ساعة الخادم («اليوم، 03:36 ص»). والحاويات تعمل
 * بتوقيت UTC افتراضاً، فكان مستخدمٌ في الكويت يرى كل وقتٍ متأخراً ثلاث ساعات عمّا حدث
 * فعلاً — في السجلّ الذي يُرجَع إليه عند الخلاف. النظام كويتي (الدينار، الأرقام، القطاعات)،
 * فالافتراضي توقيت الكويت، ويُغيَّر بـNAHJ_TIMEZONE لمن ينشر في منطقةٍ أخرى.
 */
process.env["TZ"] = process.env.NAHJ_TIMEZONE || "Asia/Kuwait";

import express from "express";
import compression from "compression";
import path from "path";
import fs from "fs";
import { apiRouter, authRouter } from "./server/routes.ts";
import { demoEntryGuard } from "./server/demoEntryGuard.ts";
import { registerPublicLiveRoutes } from "./server/liveApprovals.ts";
import { registerWidgetKeyRoutes } from "./server/widget.ts";
import { paymentPublicRouter } from "./server/paymentRoutes.ts";
import { publicRouter, spaFallbackAllowed } from "./server/publicPages.ts";
import { bootstrapFirstAccount, ensureOwnerAccount, isSecureRequest, purgeExpiredSessions, readCookie, setDemoRole, clearDemoRole } from "./server/auth.ts";
import { ensureSubscription, startBillingWorker, stopBillingWorker } from "./server/billing.ts";
import { normalizeLang } from "./server/demoLocale.ts";
import { db, DemoSandbox, DEMO_SESSION_TTL_MS, normalizeDemoSector, persistence } from "./server/db.ts";
import { listSectors } from "./server/packs/index.ts";
import { assertDurableStorage, neonMirror } from "./server/persistence.ts";
import { flushMirror } from "./server/firebase.ts";
import { startBackupWorker, stopBackupWorker } from "./server/archive.ts";
import { startNotifyWorker, stopNotifyWorker } from "./server/notify.ts";
import { randomBytes } from "node:crypto";
import { cspMiddleware, PERMISSIONS_POLICY } from "./server/securityHeaders.ts";
import { updatingPageRoute } from "./server/updatingPage.ts";
import { registerIdentityLinkRoutes } from "./server/identityLinks.ts";
import { identityDeps } from "./server/identityWiring.ts";

/*
 * Express 4 لا يلتقط وعداً مرفوضاً من معالجٍ غير متزامن: يبقى الطلب معلّقاً،
 * وفي Node الحديث يُنهي الرفضُ غير الملتقط العمليةَ كلّها — خطأُ موصلٍ واحد
 * يُسقط الخدمة عن كل المؤسسة. نلفّ كل معالجٍ في الموجّه فيصل خطؤه إلى `next`.
 */
function catchAsyncErrors(router: express.Router): void {
  const wrap = (layer: { handle: Function }) => {
    const handle = layer.handle;
    if (handle.length > 3) return; // معالج أخطاء — يُترك كما هو
    layer.handle = function (req: express.Request, res: express.Response, next: express.NextFunction) {
      try {
        const out = handle.call(this, req, res, next);
        if (out && typeof out.catch === "function") out.catch(next);
        return out;
      } catch (err) {
        next(err);
      }
    };
  };
  for (const layer of (router as unknown as { stack: Array<{ handle: Function; route?: { stack: Array<{ handle: Function }> } }> }).stack) {
    if (layer.route) layer.route.stack.forEach(wrap);
    else if ((layer.handle as unknown as { stack?: unknown }).stack) catchAsyncErrors(layer.handle as unknown as express.Router);
    else wrap(layer);
  }
}

/* `__session`: Firebase Hosting يمرّر هذه الكعكة وحدها إلى Cloud Run ويحذف ما سواها. */
const DEMO_COOKIE = "__session";
/** Demo is on by default; a deployment that must never show it sets NAHJ_DEMO_ENABLED=false. */
const demoEnabled = () => process.env.NAHJ_DEMO_ENABLED !== "false";

/* قارئ الكعكات المشترك: ترميزٌ مكسور يُعامَل كغياب، لا كخطأ 500 على كل طلب /api (وفيها الدخول). */
function readDemoCookie(req: express.Request): string {
  return readCookie(req, DEMO_COOKIE) || "";
}

/*
 * `Secure` من بروتوكول الطلب الفعلي — كما في كعكات الجلسة (انظر isSecureRequest في auth.ts).
 * كان من NODE_ENV: نشرٌ إنتاجي على http يُصدر كعكة عرضٍ `Secure` فيرميها المتصفح، فيقول
 * «/try/clinic» إنه فتح العرض ثم يُحوَّل الزائر إلى شاشة الدخول.
 */
function setDemoCookie(req: express.Request, res: express.Response, sessionId: string): void {
  const secure = isSecureRequest(req) ? "; Secure" : "";
  res.setHeader(
    "Set-Cookie",
    sessionId
      ? `${DEMO_COOKIE}=${encodeURIComponent(sessionId)}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${Math.floor(DEMO_SESSION_TTL_MS / 1000)}${secure}`
      : `${DEMO_COOKIE}=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0${secure}`,
  );
}

async function startServer() {
  const app = express();
  /*
   * المنفذ من البيئة، و3000 افتراضًا.
   *
   * لا يتغيّر شيء في النشر القائم: `Dockerfile` يعلن 3000، وCaddy يوجّه إلى
   * `nahj:3000`، ولا يضبط أحدٌ PORT هناك — فيبقى 3000 كما كان حرفيًا.
   *
   * لكنه كان رقمًا مثبّتًا لا يقرأ شيئًا، فمن يضبط PORT ظنًّا أنه فعل شيئًا لا
   * يفعل: يستمع الخادم في موضع ويُنتظر في آخر، ولا خطأ يقول ذلك. والمنصّات التي
   * تحقن المنفذ ولا تتفاوض عليه — Cloud Run مثلًا — لا تعمل معه إطلاقًا.
   */
  const PORT = Number(process.env.PORT) > 0 ? Number(process.env.PORT) : 3000;

  // Do not advertise the server framework (reduces info disclosure / fingerprinting)
  app.disable("x-powered-by");
  /*
   * النشر خلف Caddy على شبكة Docker الخاصة. بدون هذا يرى الخادم عنوان الوكيل
   * لكل زائر، فيصير حدّ محاولات الدخول لكل IP حدّاً واحداً على الجميع، ولا يُعرف
   * أن الطلب وصل مشفّراً. يُوثق بالوكلاء على الشبكات الخاصة وحدها، فلا يزوّر
   * زائرٌ من الإنترنت ترويسة X-Forwarded-For.
   */
  app.set("trust proxy", "loopback, linklocal, uniquelocal");

  /*
   * ضغط الاستجابات.
   *
   * صفحةٌ واحدة تجلب ثمانية ردودٍ JSON (العمل وحده 1.4MB، والتدقيق 0.8MB) وحزمة
   * واجهةٍ تقارب 0.8MB — بلا ضغط. على اتصال هاتفٍ هذا هو الفرق بين فتحٍ في ثانيتين
   * وفتحٍ في عشر، ومئات المستخدمين المتزامنين كانوا يشبعون الشبكة قبل المعالج.
   * النص العربي المتكرّر يُضغط إلى نحو عُشره.
   */
  app.use(compression());

  /*
   * ردود الواجهة البرمجية خاصةٌ بصاحب الجلسة: لا تُخزَّن في متصفحٍ مشترك ولا وكيل.
   * (المسارات العامة المقصود تخزينها — الأسعار والقطاعات — تضبط ترويستها بنفسها بعد هذا.)
   */
  app.use("/api", (_req, res, next) => {
    res.setHeader("Cache-Control", "no-store");
    next();
  });

  // Conservative security response headers. Frame protection (CSP frame-ancestors
  // 'self' + X-Frame-Options: SAMEORIGIN) is production-only, set with the CSP, so
  // the dev server stays embeddable (AI Studio applet preview, Vite HMR).
  /*
   * سياسة أمان المحتوى (CSP).
   *
   * كانت غائبة عمداً خشية كسر التضمين وإعادة التحميل الحيّ. والحلّ ليس غيابها بل
   * ضبطها: تُرسل في الإنتاج وحده ومعها منع العرض في إطار من أصل آخر (خادم
   * Vite للتطوير يحقن سكربتات مضمَّنة للتحميل الحيّ). السكربتات المضمَّنة في
   * الصفحات العامة تُعلَّم بـnonce لكل طلب، فلا حاجة إلى 'unsafe-inline' للسكربت.
   */
  app.use(cspMiddleware());

  app.use((_req, res, next) => {
    res.setHeader("X-Content-Type-Options", "nosniff");
    res.setHeader("Referrer-Policy", "strict-origin-when-cross-origin");
    res.setHeader("X-Permitted-Cross-Domain-Policies", "none");
    /*
     * لا شيء في نهج يطلب الكاميرا أو الموقع أو الدفع من المتصفح. الميكروفون للإملاء
     * الصوتي (أصله وحده)، والطباعة والمشاركة لا تمرّان بهذه السياسة.
     */
    res.setHeader("Permissions-Policy", PERMISSIONS_POLICY);
    /* HSTS على HTTPS وحده (مباشرةً أو خلف وكيلٍ يُعلنه) — لا يُرسل على HTTP المحلي. */
    if (_req.secure) {
      res.setHeader("Strict-Transport-Security", "max-age=15552000; includeSubDomains");
    }
    next();
  });

  /*
   * إشعارات بوابة الدفع تُركَّب قبل قارئ JSON.
   *
   * التوقيع محسوبٌ على البايتات كما أرسلها المزوّد، و`express.json` يستهلك
   * الجسم ويُعيد بناءه — فيضيع ما يُتحقق منه. وموضعُها هنا، قبل المصادقة
   * وحارس CSRF وحارس الاشتراك، مقصود: المزوّد لا يملك جلسة، ومؤسسةٌ مجمّدة
   * لعدم السداد يجب أن يصل إشعار سدادها لا أن يُردّ بـ402.
   *
   * وحمايتها توقيعها وحده: بلا توقيعٍ صحيح لا يُقرأ من الإشعار حرف.
   */
  app.use("/api/payments", paymentPublicRouter);

  // Cap JSON body size to mitigate trivial memory-exhaustion payloads
  app.use(express.json({ limit: "1mb" }));

  /*
   * الصفحة العامة — قبل المصادقة وبعد قارئ JSON.
   *
   * لا جلسة لها ولا تقرأ بيانات مؤسسة: باقاتٌ علنية وحدها. وموضعها هنا يجعل
   * رابط الأسعار يُفتح لمن لا حساب له — وهو الغرض منه.
   */
  app.use(publicRouter);

  /* البطاقة الحيّة بلا جلسة: إلغاء التسجيل من الخلفية، ونبضة Cloud Tasks (بتوكنها). */
  app.use("/api/live", registerPublicLiveRoutes(express.Router()));
  /* ودجت الشاشة الرئيسية: القراءة والسحب بمفتاحها وحده (server/widget.ts). */
  app.use("/api/widget", registerWidgetKeyRoutes(express.Router()));

  // Health check endpoints for cloud deployment and probes.
  // Point monitors at /api/health (or /_health). On Cloud Run the front end
  // reserves /healthz and answers 404 before the request reaches this server,
  // so /healthz only works locally / on a VM or plain Docker host.
  app.get("/api/health", (req, res) => {
    res.json({ status: "ok", app: "NAHJ - نهج", timestamp: new Date().toISOString() });
  });
  app.get("/healthz", (req, res) => {
    res.status(200).send("ok");
  });
  app.get("/_health", (req, res) => {
    res.status(200).send("ok");
  });

  /**
   * Demo binding. This sits AHEAD of every API route, so a request carrying a
   * demo cookie can only ever reach that visitor's own in-memory sandbox — it
   * cannot fall through to the institution's real store, and it never writes to
   * Firestore. Requests without the cookie bypass this entirely.
   */
  app.use("/api", (req, res, next) => {
    const sessionId = readDemoCookie(req);
    if (!sessionId.startsWith("demo_")) { next(); return; }
    /* لغة الواجهة تصل بترويسةٍ مع كل طلب؛ الصندوق يولّد نصوص تاريخه بها (انظر demoLocale.ts). */
    const lang = req.headers["x-nahj-lang"] ? normalizeLang(req.headers["x-nahj-lang"]) : null;
    if (!DemoSandbox.run(sessionId, DEMO_SESSION_TTL_MS, () => { if (lang) db.setLang(lang); next(); })) {
      // The sandbox aged out. Clear the cookie rather than silently serving real data.
      setDemoCookie(req, res, "");
      next();
    }
  });

  app.get("/api/demo/config", (req, res) => {
    res.json({
      enabled: demoEnabled(),
      active: DemoSandbox.isDemoRequest(),
      ttlMs: DEMO_SESSION_TTL_MS,
      /* القطاع الحالي في الصندوق، والقطاعات المتاحة لمبدّل شريط العرض. */
      sector: DemoSandbox.isDemoRequest() ? db.sectorCode : null,
      sectors: demoEnabled() ? listSectors().map(({ code, nameAr, nameEn, logo }) => ({ code, nameAr, nameEn, logo })) : [],
    });
  });

  app.post("/api/demo/enter", demoEntryGuard, (req, res) => {
    if (!demoEnabled()) { res.status(404).json({ error: "البيئة التجريبية غير مفعّلة في هذا النشر" }); return; }
    const sessionId = `demo_${randomBytes(32).toString("hex")}`;
    const sector = normalizeDemoSector(req.body?.sector);
    DemoSandbox.create(sessionId, DEMO_SESSION_TTL_MS, sector, normalizeLang(req.headers["x-nahj-lang"]));
    setDemoCookie(req, res, sessionId);
    res.json({ ok: true, demo: true, sector, ttlMs: DEMO_SESSION_TTL_MS });
  });

  /*
   * رابطٌ يُرسل: /try/clinic يفتح العرض على عيادةٍ مباشرةً.
   *
   * هو ما تضعه في رسالة لعميلٍ محتمل من قطاعه، وما تشير إليه بطاقات صفحة
   * الهبوط. ولا يُنشئ إلا صندوقاً معزولاً في الذاكرة؛ رمزٌ مجهول يعود إلى التعليم.
   */
  app.get("/try/:sector?", demoEntryGuard, (req, res) => {
    if (!demoEnabled()) { res.redirect(302, "/"); return; }
    const sessionId = `demo_${randomBytes(32).toString("hex")}`;
    DemoSandbox.create(sessionId, DEMO_SESSION_TTL_MS, normalizeDemoSector(req.params.sector));
    setDemoCookie(req, res, sessionId);
    res.redirect(302, "/app");
  });

  app.post("/api/demo/reset", (req, res) => {
    const sessionId = readDemoCookie(req);
    if (!DemoSandbox.reset(sessionId, DEMO_SESSION_TTL_MS, req.headers["x-nahj-lang"] ? normalizeLang(req.headers["x-nahj-lang"]) : undefined)) {
      res.status(410).json({ error: "انتهت الجلسة التجريبية" });
      return;
    }
    res.json({ ok: true });
  });

  app.post("/api/demo/role", (req, res) => {
    const sessionId = readDemoCookie(req);
    if (!sessionId || !setDemoRole(sessionId, req.body?.role)) {
      res.status(400).json({ error: "دور غير صالح أو لا جلسة تجريبية." });
      return;
    }
    res.json({ ok: true, role: req.body.role });
  });

  app.post("/api/demo/exit", (req, res) => {
    const sessionId = readDemoCookie(req);
    if (sessionId) { DemoSandbox.destroy(sessionId); clearDemoRole(sessionId); }
    /* `__session` يحمل أيضاً نسخة الجلسة الحقيقية: لا يُمحى إلا إن كان صندوق عرض. */
    if (!sessionId || sessionId.startsWith("demo_")) setDemoCookie(req, res, "");
    res.json({ ok: true });
  });

  /*
   * المصادقة. تأتي بعد ربط البيئة التجريبية مباشرة، لأن الزائر التجريبي لا يملك حساباً
   * أصلاً — والحارس في routes.ts يمرّره لأن طلبه مقيّد بصندوقه الخاص في الذاكرة.
   */
  /*
   * «حسابٌ واحد»: ربط حساب أبل أو قوقل بحسابٍ قائم والدخول به (server/identityLinks.ts).
   * بعد ربط البيئة التجريبية كي يعرف كل مسارٍ أنه في صندوقٍ فيرفض، وقبل موجّه المصادقة.
   * مطفأٌ ما لم يُضبط IDENTITY_GOOGLE_CLIENT_ID أو IDENTITY_APPLE_SERVICES_ID: لا زرّ ولا مسار يعمل.
   */
  registerIdentityLinkRoutes(app, identityDeps());

  app.use("/api/auth", authRouter);

  // Mount domain API routes
  catchAsyncErrors(authRouter);
  catchAsyncErrors(apiRouter);
  app.use("/api", apiRouter);

  /* مسار API مجهول يُجاب بـ404 JSON، لا بصفحة التطبيق وحالة 200. */
  app.use("/api", (_req, res) => {
    res.status(404).json({ error: "المسار غير موجود.", code: "NOT_FOUND" });
  });

  /*
   * معالج الأخطاء الأخير: JSON موحّد دائماً. بدونه يردّ Express بصفحة HTML،
   * وخارج الإنتاج تحمل تلك الصفحة أثر المكدّس كاملاً.
   */
  app.use((err: { status?: number; statusCode?: number; type?: string }, _req: express.Request, res: express.Response, next: express.NextFunction) => {
    if (res.headersSent) return next(err);
    const status = err?.status || err?.statusCode || 500;
    if (status >= 500) console.error("[NAHJ] unhandled route error:", err);
    const message = err?.type === "entity.parse.failed" ? "جسم الطلب ليس JSON صالحاً."
      : err?.type === "entity.too.large" ? "جسم الطلب أكبر من المسموح."
      : status >= 500 ? "حدث خطأ غير متوقع في الخادم." : "طلب غير صالح.";
    res.status(status).json({ error: message, code: status >= 500 ? "SERVER_ERROR" : "BAD_REQUEST" });
  });

  assertDurableStorage();
  await bootstrapFirstAccount();
  /*
   * الترخيص يُهيَّأ قبل الاستماع لا بعده.
   *
   * أول طلب قد يصل في الملّي ثانية التالية لفتح المنفذ، وحارس الاشتراك يقرأ حالةً
   * يجب أن تكون موجودة حينها — لا أن تُنشأ تحت أول قارئ لها.
   */
  ensureSubscription();
  ensureOwnerAccount();
  startBillingWorker();
  /* النسخ الدوري — لا يكتب نسخةً عند الإقلاع، فالنشر المتكرر يُزيح نسخة الأمس. */
  startBackupWorker();
  /* الإشعارات: تُحسب التذكيرات ويُفرَغ الطابور خارج مسار الطلب. */
  startNotifyWorker();

  const sessionCleanup = setInterval(() => purgeExpiredSessions(), 30 * 60_000);
  sessionCleanup.unref();

  const server = app.listen(PORT, "0.0.0.0", () => {
    console.log(`[NAHJ] Server running on http://0.0.0.0:${PORT}`);
    /* مرآة Firestore مع الإقلاع مباشرةً: المعالج متاح الآن، ويُخنق بعد انتهاء أول طلب. */
    void db.syncAllToFirebase();
  });

  /*
   * مهلة الاتصالات الخاملة أطول من مهلة الوكيل.
   *
   * مهلة Node الافتراضية خمس ثوانٍ، وCaddy (وأي موازن حمل) يُبقي اتصاله بالخادم
   * مفتوحاً دقائق ليعيد استعماله. فإذا أغلق Node الاتصال الخامل في اللحظة التي يرسل
   * فيها الوكيل عليه طلباً جديداً، ردّ الوكيل 502 لمستخدمٍ لم يخطئ بشيء — وتتكرّر
   * متقطعةً تحت الحمل فلا تُفهم. الحدّ الأعلى لـheadersTimeout يجب أن يزيد عن الأول.
   */
  server.keepAliveTimeout = 125_000;
  server.headersTimeout = 130_000;

  // إيقاف نظيف: آخر لقطة تُكتب قبل الخروج فلا تضيع ثوانٍ من العمل.
  const shutdown = (signal: string) => {
    console.log(`[NAHJ] ${signal} received — flushing state.`);
    try { persistence.flush(); stopBillingWorker(); stopBackupWorker(); stopNotifyWorker(); } catch { /* نكمل إلى مرآة Neon */ }
    // آخر لقطة إلى Neon قبل أن تُمحى الحاوية — بمهلةٍ أقصر من مهلة Cloud Run (10 ثوانٍ).
    Promise.race([Promise.allSettled([neonMirror.syncNow(), flushMirror()]), new Promise((resolve) => setTimeout(resolve, 8_000))])
      .finally(() => process.exit(0));
  };
  process.once("SIGINT", () => shutdown("SIGINT"));
  process.once("SIGTERM", () => shutdown("SIGTERM"));

  server.on("error", (err: any) => {
    console.error("[NAHJ] Server listen error:", err);
  });

  // Vite middleware for development / production static fallback
  if (process.env.NODE_ENV !== "production") {
    const { createServer: createViteServer } = await import("vite");
    const vite = await createViteServer({
      server: {
        middlewareMode: true,
        hmr: { server }, // Bind HMR to the Express server to avoid port 24678 conflicts
        /*
         * خادم التطوير يُقدّم ملفات المشروع كما هي: كان `GET /var/nahj.sqlite` يُنزّل قاعدة
         * البيانات كاملةً (الحسابات ومُجزَّآت كلمات المرور وكل الحالة التشغيلية)، وكذلك
         * كود الخادم والنسخ الاحتياطية. الإنتاج لا يتأثر (يخدم `dist` وحده)، لكن من يشغّل
         * `npm run dev` على خادمٍ مكشوف يفتح بابها. فتُحجب هذه المسارات صراحةً.
         */
        fs: {
          deny: [".env", ".env.*", "*.{crt,pem}", "**/.git/**", "**/var/**", "**/*.sqlite*", "**/backups/**", "**/server/**", "**/scripts/**", "**/server.ts"],
        },
      },
      appType: "spa",
    });
    app.use(vite.middlewares);
  } else {
    const distPath = path.join(process.cwd(), "dist");
    /* الخطوط المستضافة ذاتياً: أسماء الملفات ثابتة، فتُخزَّن سنة. */
    app.use("/fonts", express.static(path.join(distPath, "fonts"), { maxAge: "365d", immutable: true }));
    /* قبل الملفات الثابتة: سكربتها المضمَّن يحتاج nonce الطلب (server/updatingPage.ts). */
    app.get("/updating.html", updatingPageRoute(path.join(distPath, "updating.html")));
    /*
     * index.html يُرسل نصّاً لا ملفاً: سكربت المظهر المضمَّن في رأسه (src/lib/themeBoot.ts) يحتاج
     * nonce الطلب ليمرّ من CSP، وcspMiddleware يضيفه إلى كل HTML يمرّ بـres.send. ولذا يسبق «/»
     * الملفاتَ الثابتة (وإلا قدّم express.static الملف كما هو بلا nonce).
     */
    const indexPath = path.join(distPath, "index.html");
    let indexHtml: string | null = null;
    const sendIndex = (_req: express.Request, res: express.Response) => {
      if (indexHtml === null && fs.existsSync(indexPath)) indexHtml = fs.readFileSync(indexPath, "utf8");
      if (indexHtml === null) { res.status(200).send("NAHJ OS is active. Preparing static assets..."); return; }
      res.setHeader("Content-Type", "text/html; charset=utf-8");
      res.setHeader("Cache-Control", "no-cache");
      res.send(indexHtml);
    };
    app.get(["/", "/index.html"], sendIndex);
    /* ملفات الحزمة تحمل بصمة محتواها في اسمها: تُخزَّن سنة ولا يُعاد طلبها. index.html وحده no-cache. */
    app.use("/assets", express.static(path.join(distPath, "assets"), { maxAge: "365d", immutable: true, fallthrough: false }));
    app.use(express.static(distPath));
    /* ملفٌ غائب (امتداد في آخر المسار) = 404، لا صفحة التطبيق بحالة 200. */
    app.get("*", (req, res, next) => (spaFallbackAllowed(req.path) ? next() : void res.status(404).type("text/plain").send("Not found")), sendIndex);
  }
}

/* آخر شبكة أمان: رفضٌ غير ملتقط خارج الطلبات يُسجَّل ولا يُسقط الخدمة. */
process.on("unhandledRejection", (reason) => {
  console.error("[NAHJ] unhandled rejection:", reason);
});

startServer().catch((err) => {
  console.error("[NAHJ] Fatal error starting server:", err);
});
