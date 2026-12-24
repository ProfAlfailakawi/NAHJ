/*
 * مرآة Firestore — كتابةٌ فقط، من الخادم وبهويّة حساب خدمته.
 *
 * كانت تستعمل SDK العميل (بلا مصادقة)، وقواعد Firestore تمنع العملاء كلَّهم منذ
 * ٢٠٢٦-٠٩-١٧، فرُفضت كل كتابة. الآن تُرسل عبر REST برمز حساب الخدمة من خادم
 * البيانات الوصفية (كما في liveFcm.ts): يحكمها IAM، والقواعد تبقى مقفلة. وخارج
 * Google Cloud لا رمز، فلا يُكتب شيء. انظر CONNECT.md.
 */
import fs from "fs";
import path from "path";

let ready = false;
/*
 * «موصول» تعني: نجحت عمليةٌ واحدة على الأقل ولم تفشل بعدها.
 *
 * كانت تُرفع بمجرّد إنشاء عميل SDK — وهو بناءُ كائنٍ في الذاكرة لا يلمس الشبكة،
 * ينجح بمفاتيح ملفَّقة وبلا إنترنت أصلاً. فكان النشر الذي ترفض قواعدُه كلَّ
 * كتابة يعرض «وصلة قائمة» وختمَ مزامنةٍ ناجحة، وهو بالضبط النشر القائم اليوم.
 *
 * فالإثبات صار من عملٍ نجح لا من كائنٍ أُنشئ.
 */
let isConnected = false;
let lastSyncTime: string | null = null;
let connectionError: string | null = null;

/*
 * غياب ملف الإعداد يعني «لا مزامنة»، لا «تواصل مع الإنتاج».
 *
 * كانت الدالة ترتدّ إلى معرّفات مشروع الإنتاج `nahj-a27a4` مكتوبةً هنا حرفيًا.
 * فنزعُ الملف — وهو ما يفعله أيُّ من يشغّل نسخةً محلية ليعزل نفسه — لا يفصل
 * شيئًا: يبقى الخادم موصولًا بمشروع المؤسسة الحقيقي ويكتب إليه. ولا يُعلَن ذلك
 * في أي مكان؛ السطر الوحيد في السجلّ يقول «Initialized connected to project».
 *
 * ورُئي عمليًا: تشغيلٌ محلي واحد بعد نزع الملف حاول اثنتين وثلاثين كتابة على
 * `nahj-a27a4`. ولم تنجح واحدة — قواعد Firestore ترفض عملاء غير مصرَّح لهم منذ
 * ٢٠٢٦-٠٩-١٧ (انظر CONNECT.md) — فلم يُمَسّ شيء. لكن الحاجز الذي أنقذ الموقف
 * هو آخر حاجز، والاعتماد عليه وحده سوء تصميم: كان يكفي أن تكون القواعد مفتوحة
 * كما كانت قبل ذلك التاريخ ليكتب جهازُ مطوّرٍ في قاعدة المؤسسة بلا أن يقصد.
 *
 * فبلا ملفٍ لا يُهيَّأ شيء. والنشر لا يتأثر: `Dockerfile` ينسخ الملف إلى الصورة،
 * فالحاوية تجده كما كانت دائمًا.
 */
export function getFirebaseConfig(): Record<string, any> | null {
  try {
    const configPath = path.join(process.cwd(), "firebase-applet-config.json");
    if (fs.existsSync(configPath)) {
      const raw = fs.readFileSync(configPath, "utf-8");
      return JSON.parse(raw);
    }
  } catch (err) {
    console.warn("[Firebase] Could not read firebase-applet-config.json:", err);
    return null;
  }
  return null;
}

export function initFirebase() {
  if (ready) return true;
  /*
   * مفتاح إيقافٍ صريح، تضبطه الاختبارات على `off` — كي لا يكتب `npm test` في
   * مشروع الإنتاج أبداً. وهو في هذه الدالة وحدها لأن المزامنة تُنادى من مواضع
   * متفرّقة في `db.ts`.
   */
  if (String(process.env.NAHJ_FIREBASE_SYNC || "").toLowerCase() === "off") {
    connectionError = "FIREBASE_SYNC_DISABLED";
    console.warn("[Firebase] المزامنة موقوفة بـ NAHJ_FIREBASE_SYNC=off.");
    return false;
  }
  if (!getFirebaseConfig()?.projectId) {
    /* يُقال صراحةً، ولا يُترك صمتًا يُظنّ معه أن المزامنة تعمل. */
    connectionError = "FIREBASE_UNCONFIGURED";
    console.warn("[Firebase] لا ملف إعداد — المزامنة معطّلة. كل شيء يبقى في القاعدة المحلية.");
    return false;
  }
  /* لا تُرفع «موصول» هنا: أول كتابةٍ ناجحة هي التي ترفعها، وأول فشلٍ يُسقطها. */
  connectionError = null;
  ready = true;
  return true;
}

export function getFirebaseStatus() {
  const config = getFirebaseConfig();
  return {
    /* لا يكفي الإعداد: يلزم عملٌ نجح ولم يُنقض بفشلٍ بعده. */
    connected: isConnected && ready && !!lastSyncTime && !connectionError,
    /** الإعداد مقروء والمزامنة غير موقوفة — وهذا غير كونه موصولاً. */
    clientReady: ready,
    /* بلا إعداد لا يُذكر مشروعٌ بعينه: ذكرُه يوحي بوصلٍ غير قائم. */
    projectId: config?.projectId || "",
    databaseId: config?.firestoreDatabaseId || "",
    lastSyncTime,
    error: connectionError,
  };
}

let cachedToken: { value: string; expiresAt: number } | null = null;

async function accessToken(fetcher: typeof fetch) {
  if (cachedToken && cachedToken.expiresAt > Date.now()) return cachedToken.value;
  const response = await fetcher("http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/token", {
    headers: { "Metadata-Flavor": "Google" },
    signal: AbortSignal.timeout(3_000),
  });
  if (!response.ok) throw new Error(`metadata token ${response.status}`);
  const body = (await response.json()) as { access_token?: string; expires_in?: number };
  if (!body.access_token) throw new Error("metadata token missing");
  cachedToken = { value: body.access_token, expiresAt: Date.now() + ((body.expires_in ?? 300) - 60) * 1000 };
  return body.access_token;
}

function toValue(value: unknown): Record<string, unknown> {
  if (value === null) return { nullValue: null };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "number") return Number.isSafeInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  if (Array.isArray(value)) return { arrayValue: { values: value.map(toValue) } };
  return { mapValue: { fields: toFields(value as Record<string, unknown>) } };
}

function toFields(data: Record<string, unknown>) {
  return Object.fromEntries(Object.entries(data).map(([key, value]) => [key, toValue(value)]));
}

/*
 * دلالة `setDoc(..., { merge: true })`: يُكتب ما أُرسل من أوراق الحقول وحدها،
 * وما سواه في المستند باقٍ. القناع هو ما يضمن ذلك — كتابةٌ بلا قناع تستبدل
 * المستند كلَّه.
 */
function fieldPaths(data: Record<string, unknown>, prefix = ""): string[] {
  return Object.entries(data).flatMap(([key, value]) => {
    const segment = /^[A-Za-z_][A-Za-z_0-9]*$/.test(key) ? key : `\`${key.replace(/[\\`]/g, "\\$&")}\``;
    const fieldPath = prefix + segment;
    const nested = value && typeof value === "object" && !Array.isArray(value) && Object.keys(value).length > 0;
    return nested ? fieldPaths(value as Record<string, unknown>, `${fieldPath}.`) : [fieldPath];
  });
}

export type MirrorDoc = [collectionName: string, docId: string, data: Record<string, any>];

/** حدّ Firestore للكتابات في الإرسالة الواحدة. */
const MAX_WRITES = 500;
const ATTEMPTS = 3;
/** رفضٌ لا ينفع معه التكرار (مستندٌ غير صالح أو نقص صلاحية). */
let lastFailurePermanent = false;

/*
 * إرسالةٌ واحدة لكل المستندات، تُعاد عند التعثّر العابر.
 *
 * كانت المستندات تُرسل واحداً واحداً. وCloud Run يخنق المعالج حين لا يوجد طلب،
 * فتنقضي مهلة العشر ثوانٍ والردُّ واصل، ويفشل بعضها في كل إقلاع. الإرسالة الواحدة
 * ذرّية: إمّا كلُّها أو لا شيء، وإعادتها آمنة لأنها تكتب القيم نفسها.
 */
export async function syncDocsToFirestore(documents: MirrorDoc[], fetcher: typeof fetch = fetch, retryDelayMs = 500) {
  if (!documents.length) return true;
  try {
    if (!initFirebase()) return false;
    const config = getFirebaseConfig()!;
    const root = `projects/${config.projectId}/databases/${config.firestoreDatabaseId || "(default)"}/documents`;
    for (let start = 0; start < documents.length; start += MAX_WRITES) {
      const writes = documents.slice(start, start + MAX_WRITES).map(([collectionName, docId, data]) => {
        // Sanitize undefined fields which Firestore rejects
        const cleanData = JSON.parse(JSON.stringify(data));
        return {
          update: { name: `${root}/${collectionName}/${docId}`, fields: toFields(cleanData) },
          updateMask: { fieldPaths: fieldPaths(cleanData) },
        };
      });
      await commit(`https://firestore.googleapis.com/v1/${root}:commit`, JSON.stringify({ writes }), fetcher, retryDelayMs);
    }
    /* كتابةٌ نجحت: هذا وحده ما يُثبت الوصل، ويمسح خطأً سابقاً. */
    isConnected = true;
    connectionError = null;
    lastSyncTime = new Date().toISOString();
    return true;
  } catch (err: any) {
    const [collectionName, docId] = documents[0];
    const rest = documents.length > 1 ? ` (+${documents.length - 1})` : "";
    console.warn(`[Firebase] Failed to sync ${collectionName}/${docId}${rest}:`, err?.message || err);
    /*
     * وفشلٌ يُسقط الوصل ولا يكتفي بتسجيل السبب. وكان الفشل يُسجَّل بينما تبقى
     * «موصول» مرفوعة — فيتعايش على الشاشة وسمٌ أخضر مع خطأ منع صلاحية.
     */
    isConnected = false;
    connectionError = err?.message || String(err);
    return false;
  }
}

async function commit(url: string, body: string, fetcher: typeof fetch, retryDelayMs: number) {
  for (let attempt = 1; ; attempt++) {
    let failure: Error;
    let transient = true;
    try {
      const response = await fetcher(url, {
        method: "POST",
        headers: { Authorization: `Bearer ${await accessToken(fetcher)}`, "Content-Type": "application/json" },
        body,
        signal: AbortSignal.timeout(10_000),
      });
      if (response.ok) return;
      if (response.status === 401) cachedToken = null;
      const reply = (await response.json().catch(() => null)) as { error?: { status?: string; message?: string } } | null;
      failure = new Error(`${response.status} ${reply?.error?.status || ""}: ${reply?.error?.message || "write failed"}`);
      transient = response.status === 401 || response.status === 409 || response.status === 429 || response.status >= 500;
    } catch (err: any) {
      failure = err instanceof Error ? err : new Error(String(err));
    }
    lastFailurePermanent = !transient;
    if (!transient || attempt >= ATTEMPTS) throw failure;
    await new Promise((resolve) => setTimeout(resolve, retryDelayMs * attempt));
  }
}

/** Persist or sync a document to Firestore collection */
export function syncDocToFirestore(
  collectionName: string,
  docId: string,
  data: Record<string, any>,
  fetcher: typeof fetch = fetch,
) {
  return syncDocsToFirestore([[collectionName, docId, data]], fetcher, 0);
}

/*
 * طابور الكتابات الخلفية: ما يفشل يبقى فيه ويُرسل مع التالي أو عند الإيقاف،
 * ولا يضيع. وآخر قيمةٍ للمستند الواحد تكفي.
 */
const pending = new Map<string, MirrorDoc>();
let flushing: Promise<boolean> | null = null;

export function queueMirror(collectionName: string, docId: string, data: Record<string, any>) {
  const key = `${collectionName}/${docId}`;
  pending.delete(key);
  pending.set(key, [collectionName, docId, data]);
  if (pending.size > MAX_WRITES) pending.delete(pending.keys().next().value!);
  void flushMirror();
}

export function flushMirror(fetcher: typeof fetch = fetch): Promise<boolean> {
  if (flushing) return flushing;
  flushing = (async () => {
    while (pending.size) {
      /* دورةٌ واحدة من الانتظار تجمع ما كُتب في الطلب نفسه. */
      await Promise.resolve();
      const batch = Array.from(pending.entries());
      if (!(await syncDocsToFirestore(batch.map(([, doc]) => doc), fetcher))) {
        /* مستندٌ مرفوض لا يحبس ما بعده: المزامنة الكاملة عند الإقلاع القادم تعيد المحاولة. */
        if (lastFailurePermanent) for (const [key, doc] of batch) if (pending.get(key) === doc) pending.delete(key);
        lastFailurePermanent = false;
        return false;
      }
      for (const [key, doc] of batch) if (pending.get(key) === doc) pending.delete(key);
    }
    return true;
  })().finally(() => { flushing = null; });
  return flushing;
}
