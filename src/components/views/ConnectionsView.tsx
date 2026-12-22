import React, { useEffect, useState } from "react";
import { connectorTypeLabel, syncLabel } from "../../lib/labels";
import {
  CalendarDays,
  CheckCircle2,
  CircleDollarSign,
  Cloud,
  Database,
  FileCheck2,
  HardDriveDownload,
  MessageCircleMore,
  PlugZap,
  RefreshCw,
  Server,
  ShieldCheck,
  TriangleAlert,
  Users,
  Zap,
} from "lucide-react";
import type { Connector } from "../../types";
import { Dt, PageHeader, SectionTitle } from "../Primitives";
import { HonestConstellation } from "../wave/HonestConstellation";
import { DnaLive, DnaStatusHeader, useDnaFlash } from "../dna";
import { apiOrNull } from "../../lib/api";
import { useRoleAccess } from "../RoleAccessContext";

/*
 * شاشة الربط.
 *
 * كانت تقول: «جميع المهارات وسجلات التدقيق والاعتمادات وسير العمل متصلة
 * ومزامنة مع سحابة Firebase في باسم المشروع»، وتعرض وسماً أخضر نابضاً «سحابة
 * نشطة ومتصلة» وووسمَي «القواعد منشورة» و«عشر مجموعات مرآة» — كل ذلك ثابتٌ في
 * الشيفرة لا يُقرأ من حالة. والواقع أن المزامنة تُردّ بـ PERMISSION_DENIED،
 * وأن الموصلات الخمسة الأخرى لا تُخرج طلب شبكة واحداً.
 *
 * وعدٌ بتكاملٍ غير قائم يُكتشف بعد الشراء، فيُسقط الثقة بكل رقمٍ آخر في
 * المنتج — بما فيه الصادق. فالشاشة الآن تقرأ الحالة الحقيقية، وتُعلن المحاكاة
 * محاكاةً. القدرة تُبنى لاحقاً؛ الصدق شرطُ البيع اليوم.
 */

interface FirebaseStatus {
  connected: boolean;
  projectId: string;
  databaseId: string;
  lastSyncTime: string | null;
  error: string | null;
}

type Props = {
  lang: "ar" | "en";
  connectors: Connector[];
  testingId: string | null;
  onTest: (id: string) => void;
  /** في العرض: لا مرآة سحابية ولا اسم مشروعٍ حقيقي ولا رمز خطأ خام. */
  isDemo?: boolean;
};

/* الأيقونة حسب نوع الموصل لا حسب ترتيبه في القائمة. */
const TYPE_ICON: Record<string, typeof Database> = {
  database: Database, sis: FileCheck2, calendar: CalendarDays, payment: CircleDollarSign,
  crm: Users, storage: HardDriveDownload, whatsapp: MessageCircleMore, cloud: Cloud,
};

export function ConnectionsView({ lang, connectors, testingId, onTest, isDemo = false }: Props) {
  const access = useRoleAccess();
  const ar = lang === "ar";
  const [syncing, setSyncing] = useState(false);
  const [syncResult, setSyncResult] = useState<string | null>(null);
  const [syncFailed, setSyncFailed] = useState(false);
  const [cloud, setCloud] = useState<FirebaseStatus | null>(null);

  const readCloud = async () => {
    const res = await apiOrNull<{ status: FirebaseStatus }>("/firebase/status");
    if (res?.status) setCloud(res.status);
  };
  useEffect(() => { void readCloud(); }, []);

  const status = {
    healthy: connectors.filter((c) => c.status === "healthy").length,
    degraded: connectors.filter((c) => c.status === "degraded").length,
    disconnected: connectors.filter((c) => c.status === "disconnected").length,
  };

  const handleFirebaseSync = async () => {
    setSyncing(true);
    setSyncResult(null);
    try {
      const res = await apiOrNull<{ success: boolean; count: number; reason?: string }>("/firebase/sync", {
        method: "POST",
        body: "{}",
      });
      /*
       * `success: false` كان يسقط في فرع يقول "اكتملت المزامنة بنجاح" — أي أن الزر
       * يُبلّغ نجاحاً بينما لم يُكتب شيء. الفشل يُعرض الآن فشلاً، وبسببه إن عرفه الخادم.
       */
      await readCloud();
      if (res?.success) {
        setSyncResult(
          ar
            ? `تمت مزامنة ${res.count} عنصراً إلى المرآة السحابية`
            : `Synced ${res.count} entities to the cloud mirror`
        );
        setSyncFailed(false);
      } else {
        setSyncFailed(true);
        setSyncResult(
          res?.reason
            || (ar ? "تعذّرت المزامنة — لم يُكتب أي عنصر." : "Sync failed — nothing was written.")
        );
      }
    } catch {
      setSyncFailed(true);
      setSyncResult(ar ? "حدث خطأ أثناء المزامنة" : "Sync error occurred");
    } finally {
      setSyncing(false);
    }
  };

  return (
    <div className="page-enter">
      <PageHeader
        eyebrow={ar?"الربط":"CONNECTIONS"}
        title={ar ? "ما هو موصولٌ فعلاً، وما هو محاكاة." : "What is actually wired, and what is simulated."}
        hint={
          ar
            ? "بيانات نهج تُحفظ في مخزن المحرّك المحلي — وهو مصدر الحقيقة. وما دونه هنا يُعلن حالته: وصلةٌ قائمة أو محاكاةٌ لم تُطرق فيها أي نظام خارجي."
            : "NAHJ's data lives in the local engine store — the source of truth. Everything below states its real state: a live link, or a simulation that touches no external system."
        }
      />

      {/* بطاقة المرآة السحابية — كل سطرٍ فيها يُقرأ من /firebase/status. */}
      <DnaStatusHeader
        className="cloud-card dna-surface"
        headingLevel={2}
        icon={<Cloud />}
        tone={cloud?.connected ? "accent" : "slate"}
        title={<>
          {ar ? <span title="Firebase Firestore">المرآة السحابية</span> : "Cloud mirror (Firestore)"}
          <DnaLive on={Boolean(cloud?.connected)} className="cloud-live" label={cloud === null
            ? (ar ? "جارٍ قراءة الحالة" : "Reading state")
            : cloud.connected
              ? (ar ? "وصلةٌ قائمة" : "Link established")
              : (ar ? "غير موصولة" : "Not connected")} />
        </>}
        subtitle={isDemo
          ? (ar ? "في العرض التجريبي لا تُرفع أي نسخة إلى سحابة: كل ما تراه محفوظ في ذاكرة جلستك وحدها ويزول بزوالها." : "In the demo nothing is copied to any cloud: everything you see lives in your own session memory and disappears with it.")
          : ar
          ? "مصدر الحقيقة هو مخزن المحرّك المحلي؛ وهذه نسخةٌ اختيارية تُرفع إليها. وإن لم تُضبط بيانات المشروع أو رفضت قواعد الأمان الكتابة، لا تُكتب نسخة — ويُقال ذلك هنا بدل أن يُعرض وسمٌ أخضر."
          : "The local engine store is the source of truth; this is an optional copy. If the project is unconfigured or security rules reject the write, nothing is copied — and that is said here."}
        actions={
          isDemo || !access.supervise ? undefined : <button onClick={handleFirebaseSync} disabled={syncing} className="dna-btn cloud-sync">
            <RefreshCw className={syncing ? "animate-spin" : ""} />
            <span>{syncing ? (ar ? "جارٍ المحاولة..." : "Trying...") : (ar ? "جرّب رفع نسخة" : "Try a cloud copy")}</span>
          </button>
        }
      >
        <div className="cloud-facts">
          <span><Server aria-hidden="true" />{ar ? "المشروع" : "Project"}: {isDemo ? (ar ? "صندوق العرض (معزول)" : "Demo sandbox (isolated)") : cloud?.projectId || (ar ? "غير مضبوط" : "unset")}</span>
          <span><RefreshCw aria-hidden="true" />{ar ? "آخر مزامنة ناجحة" : "Last successful sync"}: {!isDemo && cloud?.lastSyncTime ? new Date(cloud.lastSyncTime).toLocaleString(ar ? "ar-KW-u-nu-latn" : "en-GB") : (ar ? "لا شيء" : "none")}</span>
        </div>
        {!isDemo && cloud?.error && (
          <div className="cloud-note warn">
            <TriangleAlert aria-hidden="true" />
            <span className="break-all">{cloud.error}</span>
          </div>
        )}
        {syncResult && (
          /* اللون والأيقونة يتبعان النتيجة الحقيقية — لا أخضر دائماً مهما حدث. */
          <div className={`cloud-note ${syncFailed ? "warn" : "ok"}`}>
            {syncFailed ? <TriangleAlert aria-hidden="true" /> : <CheckCircle2 aria-hidden="true" />}
            <span>{syncResult}</span>
          </div>
        )}
      </DnaStatusHeader>

      <div className="connections-layout">
        <section className="connection-map surface">
          {/* عقدةٌ لكل موصلٍ موجود (الكوكبة الصادقة)؛ الحالة المجمّعة كانت تُرسم أعداداً. */}
          <HonestConstellation ar={ar} connectors={connectors} testingId={testingId} />
          <span className="sr-only">{ar ? `سليم ${status.healthy}، متراجع ${status.degraded}، منقطع ${status.disconnected}` : `Healthy ${status.healthy}, degraded ${status.degraded}, disconnected ${status.disconnected}`}</span>
        </section>

        <section className="connection-list surface-strong">
          <SectionTitle
            title={ar ? "الموصلات" : "Connectors"}
            meta={ar
              ? `${connectors.filter(c => c.mode !== "live").length} محاكاة من ${connectors.length}`
              : `${connectors.filter(c => c.mode !== "live").length} simulated of ${connectors.length}`}
          />
          <div>
            {connectors.some(c => c.mode !== "live") && (
              <p className="connector-sim-note"><Zap aria-hidden="true" />{ar ? "المحاكاة: لا يخرج منها طلب شبكة، والأرقام للعرض." : "Simulated: no network calls; figures are illustrative."}</p>
            )}
            {connectors.map((c) => (
              <React.Fragment key={c.id}><ConnectorRow c={c} ar={ar} testing={testingId === c.id} onTest={onTest} /></React.Fragment>
            ))}
          </div>
        </section>
      </div>
    </div>
  );
}

/* وميضٌ واحد هادئ على الصف حين ينتهي فحصه — لا عند أول عرض ولا عند بدء الفحص. */
function ConnectorRow({ c, ar, testing, onTest }: { c: Connector; ar: boolean; testing: boolean; onTest: (id: string) => void }) {
  const was = React.useRef(testing);
  const finished = React.useRef(0);
  if (was.current && !testing) finished.current += 1;
  was.current = testing;
  const flash = useDnaFlash(finished.current);
  const access = useRoleAccess();
  const Icon = TYPE_ICON[c.type] || PlugZap;
  return (
    <article className="connector-row" {...flash}>
      <span className={`connector-icon status-${c.status}`}>
        <Icon />
      </span>
      <div>
        <strong><Dt t={c.name} ar={ar} />{c.mode !== "live" && <em className="connector-sim-badge" title={ar ? "محاكاة — لا يخرج منها طلب شبكة، والأرقام للعرض" : "Simulated — no network calls; figures are illustrative"}>{ar ? "محاكاة" : "Simulated"}</em>}</strong>
        <small>
          {connectorTypeLabel(c.type, ar)} · {syncLabel(c.lastSync, ar)}
        </small>
      </div>
      <span className={`health status-${c.status}`}>
        {c.status === "healthy" ? <CheckCircle2 /> : <TriangleAlert />}
      </span>
      {access.write && <button
        disabled={testing}
        onClick={() => onTest(c.id)}
        title={ar ? "فحص" : "Test"}
      >
        <RefreshCw className={testing ? "spin" : ""} />
      </button>}
    </article>
  );
}
