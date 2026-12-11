import { createHash } from "node:crypto";
import { currentStoreKey, db, persistence, requestAccount } from "../db.ts";
import { ConnectorLayer } from "./connectors.ts";
import { PolicyEngine } from "./policyEngine.ts";
import {
  McpServerInfo,
  McpToolDefinition,
  McpResourceDefinition,
  McpPromptDefinition,
  McpToolExecutionRecord,
} from "../../src/types/index.ts";

interface McpRegistry {
  servers: McpServerInfo[];
  tools: McpToolDefinition[];
  resources: McpResourceDefinition[];
  recentExecutions: McpToolExecutionRecord[];
}

/* مفتاحه مخزن الطلب (انظر currentStoreKey): صندوقٌ يُمحى فيُمحى سجلّه معه. */
const registries = new WeakMap<object, McpRegistry>();

export class McpEngine {
  private static protocolVersion = "2024-11-05";

  /*
   * سجلّ خوادم MCP.
   *
   * واحدٌ منها حقيقي: نهج نفسه. مسار `/api/mcp/rpc` يستقبل JSON-RPC 2.0
   * ويجيب `initialize` و`tools/list` و`tools/call` فعلاً — فأي عميل MCP
   * يستطيع أن يتكلّم معه. والأربعة الباقية كانت تُعرض «connected» بعناوين
   * تشير إلى التطبيق نفسه (`0.0.0.0:3000`)، وبأنواع مصادقة (mTLS، JWT) لا
   * وجود لها، ووقت استجابةٍ يُولَّد بـ`Math.random`. فمن يقرأ الشاشة يظنّ
   * المؤسسة موصولةً بخمسة أنظمة، ولا خادم واحد منها قائم.
   *
   * فصارت تُعلن نفسها محاكاةً، وعناوينها لا تدّعي مساراً لا يستقبل شيئاً.
   */
  private static readonly seedServers: McpServerInfo[] = [
    {
      id: "sis-mcp-server",
      name: "Future SIS Core MCP Server",
      description: "يوفر أدوات الاستعلام عن مقاعد الطلاب، تسجيل الشعب، والرسوم الدراسية المعتمدة عبر ربط أدوات الذكاء.",
      transport: "sse",
      endpointUrl: "",
      status: "disconnected",
      mode: "simulated",
      protocolVersion: "2024-11-05",
      latencyMs: 0,
      toolsCount: 3,
      resourcesCount: 2,
      promptsCount: 1,
      lastPing: "",
      authType: "—",
      capabilities: {
        tools: true,
        resources: true,
        prompts: true,
        logging: true,
      },
    },
    {
      id: "docvault-ocr-mcp-server",
      name: "DocVault Vision & OCR MCP Server",
      description: "خادم أدوات متخصص في قراءة وفحص البطاقات المدنية، استخراج تاريخ الميلاد، ومطابقة الهوية.",
      transport: "http",
      endpointUrl: "",
      status: "disconnected",
      mode: "simulated",
      protocolVersion: "2024-11-05",
      latencyMs: 0,
      toolsCount: 2,
      resourcesCount: 1,
      promptsCount: 1,
      lastPing: "",
      authType: "—",
      capabilities: {
        tools: true,
        resources: true,
        prompts: false,
        logging: true,
      },
    },
    {
      id: "knet-payment-mcp-server",
      name: "K-Net Payment Gateway MCP Server",
      description: "بوابة الدفع الإلكتروني K-Net المربوطة بمحرك الحوكمة والسياسات المالية الصارمة لمنع المعاملات دون اعتماد.",
      transport: "http",
      endpointUrl: "",
      status: "disconnected",
      mode: "simulated",
      protocolVersion: "2024-11-05",
      latencyMs: 0,
      toolsCount: 2,
      resourcesCount: 1,
      promptsCount: 0,
      lastPing: "",
      authType: "—",
      capabilities: {
        tools: true,
        resources: true,
        prompts: false,
        logging: true,
      },
    },
    {
      id: "calendar-mcp-server",
      name: "Campus Tour Calendar MCP Server",
      description: "إدارة مواعيد المقابلات والجولات التعريفية مع مديري المراحل وموظفي القبول.",
      transport: "sse",
      endpointUrl: "",
      status: "disconnected",
      mode: "simulated",
      protocolVersion: "2024-11-05",
      latencyMs: 0,
      toolsCount: 2,
      resourcesCount: 1,
      promptsCount: 1,
      lastPing: "",
      authType: "—",
      capabilities: {
        tools: true,
        resources: true,
        prompts: true,
        logging: true,
      },
    },
    {
      id: "company-brain-mcp-server",
      name: "نهج — خادم MCP (يستقبل الطلبات فعلاً)",
      description: "خادم الذاكرة المؤسسية واللوائح الإدارية المعتمدة وتحديد تضارب السياسات وسجل الحوكمة.",
      transport: "in_memory",
      endpointUrl: "/api/mcp/rpc",
      status: "connected",
      mode: "self",
      protocolVersion: "2024-11-05",
      latencyMs: 4,
      toolsCount: 3,
      resourcesCount: 3,
      promptsCount: 2,
      lastPing: "",
      authType: "جلسة نهج (نفس مصادقة الواجهة)",
      capabilities: {
        tools: true,
        resources: true,
        prompts: true,
        logging: true,
      },
    },
  ];

  private static readonly seedTools: McpToolDefinition[] = [
    {
      name: "sis_check_seats",
      serverId: "sis-mcp-server",
      serverName: "Future SIS Core MCP Server",
      description: "Query real-time available classroom capacity and open sections for a target academic grade.",
      descriptionAr: "الاستعلام اللحظي من نظام شؤون الطلبة عن المقاعد المتاحة والشعب المفتوحة للمرحلة الدراسية.",
      category: "sis",
      requiresPolicyCheck: false,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          grade: {
            type: "string",
            description: "Academic grade level (e.g., 'KG1', 'KG2', 'Grade 1')",
            enum: ["KG1", "KG2", "Grade 1", "Grade 2"],
            default: "KG2",
          },
          academicYear: {
            type: "string",
            description: "Target academic year",
            default: "2025/2026",
          },
        },
        required: ["grade"],
      },
      exampleParams: { grade: "KG2", academicYear: "2025/2026" },
    },
    {
      name: "sis_get_tuition_fees",
      serverId: "sis-mcp-server",
      serverName: "Future SIS Core MCP Server",
      description: "Fetch authoritative tuition fees and installment schedules without AI hallucination.",
      descriptionAr: "جلب الرسوم الدراسية المعتمدة وجدول الأقساط مباشرة من المصدر الرسمي دون تخمين.",
      category: "sis",
      requiresPolicyCheck: false,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          grade: {
            type: "string",
            description: "Academic grade code",
            default: "KG2",
          },
        },
        required: ["grade"],
      },
      exampleParams: { grade: "KG2" },
    },
    {
      name: "sis_reserve_seat",
      serverId: "sis-mcp-server",
      serverName: "Future SIS Core MCP Server",
      description: "Temporarily hold a seat reservation pending parent document completion.",
      descriptionAr: "حجز مقعد مؤقت للطالب ريثما تكتمل إجراءات التسجيل والمقابلة.",
      category: "sis",
      requiresPolicyCheck: true,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          studentName: { type: "string", description: "Full student name in Arabic" },
          grade: { type: "string", description: "Grade level" },
          holdDurationHours: { type: "number", description: "Reservation hold window in hours", default: 48 },
        },
        required: ["studentName", "grade"],
      },
      exampleParams: { studentName: "يوسف أحمد", grade: "KG2", holdDurationHours: 48 },
    },
    {
      name: "ocr_verify_civil_id",
      serverId: "docvault-ocr-mcp-server",
      serverName: "DocVault Vision & OCR MCP Server",
      description: "Process Kuwait Civil ID image, extract birth date, calculate age, verify validity against ministry age cutoff.",
      descriptionAr: "فحص صورة البطاقة المدنية الكويتية، استخراج تاريخ الميلاد وحساب السن والتحقق من صلاحيتها.",
      category: "documents",
      requiresPolicyCheck: true,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          civilIdNumber: { type: "string", description: "12-digit Kuwait Civil ID" },
          studentName: { type: "string", description: "Applicant student name" },
          documentImageRef: { type: "string", description: "Encrypted image storage reference" },
        },
        required: ["civilIdNumber"],
      },
      exampleParams: {
        civilIdNumber: "319081200192",
        studentName: "يوسف أحمد",
        documentImageRef: "vault://docs/civil-id-sample.png",
      },
    },
    {
      name: "calendar_book_tour",
      serverId: "calendar-mcp-server",
      serverName: "Campus Tour Calendar MCP Server",
      description: "Book an admission interview and school campus tour slot in Google Calendar.",
      descriptionAr: "حجز موعد المقابلة الشخصية والجولة المدرسية في تقويم لجان القبول.",
      category: "calendar",
      requiresPolicyCheck: false,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          studentName: { type: "string", description: "Student Name" },
          preferredTime: { type: "string", description: "Slot time description", default: "الخميس القادم — 04:30 مساءً" },
          contactPhone: { type: "string", description: "Guardian mobile phone", default: "+965 99887766" },
        },
        required: ["studentName", "preferredTime"],
      },
      exampleParams: {
        studentName: "يوسف أحمد",
        preferredTime: "الخميس القادم — 04:30 مساءً",
        contactPhone: "+965 99887766",
      },
    },
    {
      name: "knet_create_invoice",
      serverId: "knet-payment-mcp-server",
      serverName: "K-Net Payment Gateway MCP Server",
      description: "Generate official K-Net payment invoice link. Gated by POL-FIN-02 (> 50 KWD requires Manager signoff).",
      descriptionAr: "إنشاء فاتورة ورابط دفع إلكتروني K-Net. محكومة بسياسة POL-FIN-02 (المبالغ فوق 50 د.ك تتطلب موافقة المدير).",
      category: "finance",
      requiresPolicyCheck: true,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          studentName: { type: "string", description: "Student full name" },
          amountKwd: { type: "number", description: "Total amount in Kuwaiti Dinars", default: 1500 },
          feeType: { type: "string", description: "Tuition installment or seat deposit", default: "tuition_deposit" },
          approvalToken: { type: "string", description: "ID of an APPROVED approval request for this exact amount and student (required if amount > 50 KWD; single use, valid 24h after the decision)" },
        },
        required: ["studentName", "amountKwd"],
      },
      exampleParams: {
        studentName: "يوسف أحمد",
        amountKwd: 1500,
        feeType: "tuition_deposit",
      },
    },
    {
      name: "brain_query_policies",
      serverId: "company-brain-mcp-server",
      serverName: "NAHJ Company Brain Knowledge MCP Server",
      description: "Query codified organizational policies and truth hierarchy in Company Brain.",
      descriptionAr: "الاستعلام من العقل التشغيلي عن السياسات المعتمدة وترتيب مراجع الحقيقة.",
      category: "brain",
      requiresPolicyCheck: false,
      idempotent: true,
      inputSchema: {
        type: "object",
        properties: {
          policyCodeOrTopic: { type: "string", description: "Policy code or query string", default: "POL-FIN-02" },
        },
        required: ["policyCodeOrTopic"],
      },
      exampleParams: { policyCodeOrTopic: "POL-FIN-02" },
    },
  ];

  private static readonly seedResources: McpResourceDefinition[] = [
    {
      uri: "nahj://sis/capacity/kg2",
      name: "سعة مقاعد مرحلة الروضة الثانية KG2 (حي)",
      serverId: "sis-mcp-server",
      mimeType: "application/json",
      description: "بيانات حية محدثة فورياً من قاعدة بيانات شؤون الطلبة توضح إجمالي المقاعد (25) والمقاعد الشاغرة (4).",
      previewContent: JSON.stringify(
        {
          grade: "KG2",
          totalCapacity: 25,
          enrolledCount: 21,
          availableSeats: 4,
          waitlistCount: 2,
          lastSync: new Date().toISOString(),
        },
        null,
        2
      ),
    },
    {
      uri: "nahj://sis/tuition-catalog-2026",
      name: "جدول الرسوم الدراسية المعتمد 2025/2026",
      serverId: "sis-mcp-server",
      mimeType: "application/json",
      description: "الأسعار الرسمية المعتمدة لجميع المراحل الدراسية في أكاديمية المستقبل.",
      previewContent: JSON.stringify(
        {
          academicYear: "2025/2026",
          grades: {
            KG1: { tuition: 1400, deposit: 200 },
            KG2: { tuition: 1500, deposit: 250 },
            Grade1: { tuition: 1850, deposit: 300 },
          },
          discounts: {
            siblingsSecondChild: "10%",
            siblingsThirdChild: "15%",
            staffChildren: "50%",
          },
        },
        null,
        2
      ),
    },
    {
      uri: "nahj://brain/policies/POL-FIN-02",
      name: "سياسة الحوكمة المالية POL-FIN-02 (تحديد الصلاحيات)",
      serverId: "company-brain-mcp-server",
      mimeType: "text/markdown",
      description: "اللائحة المالية الصريحة: يحظر على الذكاء الاصطناعي إصدار فواتير أو دفعات أعلى من 50 د.ك دون توقيع بشري.",
      previewContent: `# لائحة الصلاحيات المالية 2026 (POL-FIN-02)
- الحد الأقصى للإجراء المالي التلقائي (تنفيذ آلي): 50 د.ك (فقط لفتح الملفات).
- أي فاتورة سداد، رسوم تسجيل، أو طلب استرجاع تتجاوز 50 د.ك تتطلب موافقة صريحة من (مديرة القبول نورة خالد).
- لا يجوز التجاوز أو الاستثناء الودي بدون توقيع خطي موثق في سجل التدقيق.`,
    },
    {
      uri: "nahj://brain/hierarchy-of-truth",
      name: "هرمية الموثوقية ومصادر الحقيقة في المنظمة",
      serverId: "company-brain-mcp-server",
      mimeType: "text/plain",
      description: "ترتيب مصادر الحقيقة عند حدوث أي تضارب تشغيلي في المنظمة.",
      previewContent: `1. Live Authoritative System (SIS Billing API / Calendar DB)
2. Approved Institutional Policy (Admission Policy v2)
3. Approved Structured Data (Program Catalog)
4. Approved Current Document (Ministry Directive 2026)
5. Official Website Content
6. Historical Approved Communications
7. Observed / Unverified Employee Behavior (Lowest Authority)`,
    },
  ];

  private static prompts: McpPromptDefinition[] = [
    {
      name: "guardian_admission_intake",
      serverId: "sis-mcp-server",
      description: "Workflow prompt guiding guardian conversational admission intake in Kuwaiti/Gulf tone.",
      arguments: [
        { name: "guardianName", description: "Guardian name", required: false },
        { name: "childName", description: "Child name", required: true },
        { name: "targetGrade", description: "Target Grade", required: true },
      ],
      templatePreview:
        "أنت موظف القبول الذكي في أكاديمية المستقبل. رحب بولي الأمر بلهجة كويتية مهذبة، استعلم فوراً عبر MCP عن مقاعد {{targetGrade}}، ووجهه لرفع البطاقة المدنية.",
    },
    {
      name: "policy_drift_check",
      serverId: "company-brain-mcp-server",
      description: "Prompt for analyzing differences between employee actions and approved policy.",
      arguments: [
        { name: "observedAction", description: "Observed action by employee", required: true },
        { name: "policyCode", description: "Policy code", required: true },
      ],
      templatePreview:
        "قارن بين التصرف المرصود '{{observedAction}}' والسياسة الرسمية '{{policyCode}}'. حدد هل هو تباين مقبول أم انحراف إجرائي يستوجب التنبيه.",
    },
  ];

  private static readonly seedExecutions: McpToolExecutionRecord[] = [
    {
      id: "exec_mcp_1",
      timestamp: "10:15 AM",
      toolName: "sis_check_seats",
      serverName: "Future SIS Core MCP Server",
      parameters: { grade: "KG2", academicYear: "2025/2026" },
      result: { availableSeats: 4, maxCapacity: 25, openSections: ["الشعبة أ (الصباحية)", "الشعبة ب (المختلطة)"] },
      latencyMs: 18,
      status: "success",
      idempotencyKey: "idem_mcp_check_kg2_1015",
    },
    {
      id: "exec_mcp_2",
      timestamp: "10:16 AM",
      toolName: "ocr_verify_civil_id",
      serverName: "DocVault Vision & OCR MCP Server",
      parameters: { civilIdNumber: "319081200192", studentName: "يوسف أحمد" },
      result: { isValid: true, extractedAgeMonths: 65, determinedGrade: "KG2 - الروضة الثانية" },
      latencyMs: 115,
      status: "success",
      idempotencyKey: "idem_mcp_ocr_319081",
    },
    {
      id: "exec_mcp_3",
      timestamp: "10:16 AM",
      toolName: "knet_create_invoice",
      serverName: "K-Net Payment Gateway MCP Server",
      parameters: { studentName: "يوسف أحمد", amountKwd: 1500 },
      result: { requiresApproval: true, policyBlocked: "POL-FIN-02", reason: "1,500 KWD > 50 KWD limit" },
      latencyMs: 12,
      status: "success",
      idempotencyKey: "idem_mcp_knet_1500",
      policyCode: "POL-FIN-02",
      requiresApproval: true,
    },
  ];

  /*
   * السجلّ الحيّ لكل مخزن — لا حالةٌ ساكنة واحدة للعملية كلها.
   *
   * كانت الخوادم والأدوات والتنفيذات حقولاً ساكنة في الصنف، فيتشاركها كل صندوق
   * عرضٍ (/try بلا حساب، وهويّته فيه «مشرف») مع المؤسسة الحقيقية: يرى الزائر
   * تنفيذاتها بمعاملاتها (رقمٌ مدني واسم)، ويحذف خوادمها المسجّلة، ويسجّل خوادم
   * تظهر في شاشتها وتُحتسب من حصّة باقتها. وصار لكل مخزنٍ سجلّه، يُبذر من
   * التعريفات أعلاه عند أول قراءة ويُمحى مع صندوقه.
   */
  private static registry(): McpRegistry {
    const key = currentStoreKey();
    let registry = registries.get(key);
    if (!registry) {
      /*
       * الخوادم المسجّلة تُقرأ من مخزن الطلب نفسه (محفوظةً للمؤسسة، فارغةً
       * لصندوق العرض) بالمراجع نفسها — فما يُسجَّل أو يُحذف هنا يُحفظ هناك.
       */
      const registered = Array.isArray(db.mcpRegisteredServers)
        ? db.mcpRegisteredServers.filter((server) => server && typeof server.id === "string" && server.mode === "declared")
        : [];
      registry = {
        servers: [...structuredClone(this.seedServers), ...registered],
        tools: structuredClone(this.seedTools),
        resources: structuredClone(this.seedResources),
        recentExecutions: structuredClone(this.seedExecutions),
      };
      registries.set(key, registry);
    }
    return registry;
  }

  private static get servers(): McpServerInfo[] { return this.registry().servers; }
  private static get tools(): McpToolDefinition[] { return this.registry().tools; }
  private static set tools(value: McpToolDefinition[]) { this.registry().tools = value; }
  private static get resources(): McpResourceDefinition[] { return this.registry().resources; }
  private static set resources(value: McpResourceDefinition[]) { this.registry().resources = value; }
  private static get recentExecutions(): McpToolExecutionRecord[] { return this.registry().recentExecutions; }

  // Public Getters
  public static getServers(): McpServerInfo[] {
    return this.servers;
  }

  public static getTools(): McpToolDefinition[] {
    return this.tools;
  }

  public static getResources(): McpResourceDefinition[] {
    return this.resources;
  }

  public static getPrompts(): McpPromptDefinition[] {
    return this.prompts;
  }

  public static getRecentExecutions(): McpToolExecutionRecord[] {
    return this.recentExecutions;
  }

  /**
   * يسجّل عنوان خادم MCP خارجي.
   *
   * تسجيلٌ لا وصل: نهج لا يفتح اتصالاً بعدُ بخوادم خارجية، فالعنوان يُحفظ
   * ويُعلَن «مسجَّل لم يُتصل به». وكان التسجيل يُعلن الخادم «connected» بوقت
   * استجابةٍ مكتوب، بل ويخترع له أداةً «مكتشفةً آلياً» لم تُكتشف من أحد —
   * فيُبنى على وهم الاكتشاف سلوكٌ يُنفَّذ.
   */
  public static registerServer(newServer: Partial<McpServerInfo>): McpServerInfo {
    /*
     * التحقق من المدخل — كان كل شيء يُقبل كما وصل: اسمٌ كائنٌ (يكسر رسم الشاشة كلها)،
     * عنوانٌ فارغ أو `javascript:`، ومعرّفٌ من العميل قد يطابق خادماً مدمجاً فيُكرّر
     * معرّفه ويُحذف أحدهما بالآخر. المعرّف يُولَّد هنا دائماً.
     */
    const bad = (message: string) => Object.assign(new Error(message), { status: 400 });
    const body = (newServer || {}) as Record<string, unknown>;
    const name = typeof body.name === "string" ? body.name.trim() : "";
    if (name.length < 2 || name.length > 120) throw bad("اسم الخادم يجب أن يكون بين حرفين و120 حرفاً.");
    const endpoint = typeof body.endpointUrl === "string" ? body.endpointUrl.trim() : "";
    let parsed: URL | null = null;
    try { parsed = new URL(endpoint); } catch { parsed = null; }
    if (!parsed || !["http:", "https:"].includes(parsed.protocol) || endpoint.length > 500) {
      throw bad("عنوان الخادم يجب أن يكون رابط http أو https صالحاً.");
    }
    const transport = String(body.transport || "sse");
    if (!["sse", "http", "stdio", "in_memory"].includes(transport)) throw bad("نوع النقل غير معروف.");
    if (this.servers.some((existing) => existing.endpointUrl === endpoint)) throw Object.assign(new Error("هذا العنوان مسجَّل من قبل."), { status: 409 });
    if (this.servers.length >= 50) throw Object.assign(new Error("بلغت الحدّ الأقصى من الخوادم المسجَّلة (50)."), { status: 409 });
    const description = typeof body.description === "string" && body.description.trim() ? body.description.trim().slice(0, 300) : "External Model Context Protocol Server";
    const authType = typeof body.authType === "string" ? body.authType.trim().slice(0, 40) : "";
    newServer = { name, endpointUrl: endpoint, transport: transport as McpServerInfo["transport"], description, authType };
    const server: McpServerInfo = {
      id: `ext-mcp-${Date.now()}-${Math.random().toString(36).slice(2, 7)}`,
      name: newServer.name!,
      description: newServer.description!,
      transport: newServer.transport!,
      endpointUrl: newServer.endpointUrl!,
      mode: "declared",
      status: "disconnected",
      protocolVersion: "2024-11-05",
      latencyMs: 0,
      toolsCount: 0,
      resourcesCount: 0,
      promptsCount: 0,
      isExternal: true,
      lastPing: "",
      authType: newServer.authType || "—",
      capabilities: {
        tools: false,
        resources: false,
        prompts: false,
        logging: false,
      },
    };

    this.servers.push(server);
    db.mcpRegisteredServers.push(server);

    db.logAudit({
      actorType: "human",
      actorName: db.getCurrentUser().name,
      action: "REGISTER_MCP_SERVER",
      policyCode: "MCP-GOV-01",
      provenance: server.endpointUrl,
      risk: "medium",
      latencyMs: 25,
      details: `تسجيل عنوان خادم MCP خارجي: ${server.name}. لم يُفتح اتصال ولم تُكتشف أدوات — التسجيل حفظُ عنوان.`,
      status: "success",
    });

    return server;
  }

  // Remove External Server
  public static removeServer(serverId: string): boolean {
    const idx = this.servers.findIndex((s) => s.id === serverId);
    if (idx !== -1) {
      const removed = this.servers[idx];
      this.servers.splice(idx, 1);
      const saved = db.mcpRegisteredServers.findIndex((s) => s.id === serverId);
      if (saved !== -1) db.mcpRegisteredServers.splice(saved, 1);
      this.tools = this.tools.filter((t) => t.serverId !== serverId);
      this.resources = this.resources.filter((r) => r.serverId !== serverId);
      return true;
    }
    return false;
  }

  /**
   * يفحص خادماً.
   *
   * وما يُفحص فعلاً واحد: نهج نفسه — يُنفَّذ عليه `initialize` ويُقاس زمنه
   * حقيقةً. وما عداه لا يُطرق: لا اتصال يُفتح، فلا يُخترع له وقت استجابة.
   *
   * وكان الفحص يكتب «connected» ووقتاً من `Math.random()` لأي خادم مهما كان —
   * رقمٌ يبدو قياساً وليس منه شيء.
   */
  public static async pingServer(serverId: string): Promise<{ status: string; latencyMs: number | null; mode: string }> {
    const server = this.servers.find((s) => s.id === serverId);
    if (!server) return { status: "not_found", latencyMs: null, mode: "" };

    if (server.mode !== "self") {
      server.lastPing = "";
      server.status = "disconnected";
      server.latencyMs = 0;
      return {
        status: server.mode === "declared" ? "declared_not_contacted" : "simulated",
        latencyMs: null,
        mode: server.mode,
      };
    }

    const start = Date.now();
    const response = await this.handleJsonRpc({ jsonrpc: "2.0", id: `ping_${start}`, method: "initialize", params: {} });
    const latencyMs = Math.max(1, Date.now() - start);
    const healthy = Boolean(response?.result?.protocolVersion);
    server.lastPing = new Date().toISOString();
    server.status = healthy ? "healthy" : "degraded";
    server.latencyMs = latencyMs;
    return { status: healthy ? "healthy" : "degraded", latencyMs, mode: "self" };
  }

  // Standard JSON-RPC 2.0 Dispatcher (The Heart of Model Context Protocol)
  public static async handleJsonRpc(payload: any): Promise<any> {
    const { jsonrpc, id, method, params } = payload;
    if (jsonrpc !== "2.0") {
      return {
        jsonrpc: "2.0",
        id: id || null,
        error: { code: -32600, message: "Invalid Request: Only JSON-RPC 2.0 is supported" },
      };
    }

    const start = Date.now();

    switch (method) {
      case "initialize":
        return {
          jsonrpc: "2.0",
          id,
          result: {
            protocolVersion: this.protocolVersion,
            capabilities: {
              tools: { listChanged: true },
              resources: { subscribe: true, listChanged: true },
              prompts: { listChanged: true },
              logging: {},
            },
            serverInfo: {
              name: "NAHJ Model Context Protocol Enterprise Hub",
              version: "1.0.0",
              vendor: "NAHJ Technologies Kuwait",
            },
          },
        };

      case "ping":
        return {
          jsonrpc: "2.0",
          id,
          result: { status: "pong", timestamp: new Date().toISOString() },
        };

      case "tools/list":
        return {
          jsonrpc: "2.0",
          id,
          result: {
            tools: this.tools.map((t) => ({
              name: t.name,
              description: `${t.description} (${t.descriptionAr})`,
              inputSchema: t.inputSchema,
            })),
          },
        };

      case "tools/call": {
        const toolName = params?.name;
        const toolArgs = params?.arguments || {};
        const callResult = await this.executeTool(toolName, toolArgs);
        return {
          jsonrpc: "2.0",
          id,
          result: {
            content: [
              {
                type: "text",
                text: JSON.stringify(callResult.result, null, 2),
              },
            ],
            isError: callResult.status === "error",
            meta: {
              latencyMs: Date.now() - start,
              idempotencyKey: callResult.idempotencyKey,
              requiresApproval: callResult.requiresApproval,
              policyCode: callResult.policyCode,
            },
          },
        };
      }

      case "resources/list":
        return {
          jsonrpc: "2.0",
          id,
          result: {
            resources: this.resources.map((r) => ({
              uri: r.uri,
              name: r.name,
              mimeType: r.mimeType,
              description: r.description,
            })),
          },
        };

      case "resources/read": {
        const uri = params?.uri;
        const res = this.resources.find((r) => r.uri === uri);
        if (!res) {
          return {
            jsonrpc: "2.0",
            id,
            error: { code: -32602, message: `Resource not found: ${uri}` },
          };
        }
        return {
          jsonrpc: "2.0",
          id,
          result: {
            contents: [
              {
                uri: res.uri,
                mimeType: res.mimeType,
                text: res.previewContent,
              },
            ],
          },
        };
      }

      case "prompts/list":
        return {
          jsonrpc: "2.0",
          id,
          result: {
            prompts: this.prompts.map((p) => ({
              name: p.name,
              description: p.description,
              arguments: p.arguments,
            })),
          },
        };

      case "prompts/get": {
        const promptName = params?.name;
        const prompt = this.prompts.find((p) => p.name === promptName);
        if (!prompt) {
          return {
            jsonrpc: "2.0",
            id,
            error: { code: -32602, message: `Prompt not found: ${promptName}` },
          };
        }
        return {
          jsonrpc: "2.0",
          id,
          result: {
            description: prompt.description,
            messages: [
              {
                role: "user",
                content: {
                  type: "text",
                  text: prompt.templatePreview || "System Prompt",
                },
              },
            ],
          },
        };
      }

      default:
        return {
          jsonrpc: "2.0",
          id,
          error: { code: -32601, message: `Method not found: ${method}` },
        };
    }
  }

  /**
   * يفتح طلب اعتمادٍ حقيقياً حين توقف السياسة إصدار فاتورة (يُركَّب من routes.ts).
   * يعيد معرّف الطلب الذي يُعاد به الاستدعاء بعد اعتماده، أو سبب تعذّر فتحه.
   */
  public static approvalGate?: (input: { args: Record<string, any>; amount: number; reasonCode: string; reasonDescription: string; requiredRole?: string }) => Promise<{ id?: string; note?: string }>;

  /**
   * بصمة وسائط الاستدعاء كلها (ما عدا الرمز) بعد توحيد الترتيب والمبلغ. تُخزَّن عند فتح الطلب وتُقارَن عند الاستهلاك،
   * فلا يتغيّر شيءٌ بين ما اعتُمد وما يُنفَّذ.
   */
  public static invoiceArgsHash(args: Record<string, any>, amount: number): string {
    const canonical = (value: unknown): unknown => Array.isArray(value) ? value.map(canonical)
      : value && typeof value === "object" ? Object.fromEntries(Object.entries(value as Record<string, unknown>).sort(([a], [b]) => a < b ? -1 : 1).map(([k, v]) => [k, canonical(v)]))
      : typeof value === "string" ? value.trim() : value;
    const { approvalToken: _token, ...rest } = args;
    return createHash("sha256").update(JSON.stringify(canonical({ ...rest, amountKwd: amount }))).digest("hex");
  }

  /** مدة صلاحية الموافقة لإصدار الفاتورة بعد قرار المعتمِد. */
  public static readonly INVOICE_APPROVAL_TTL_MS = 24 * 60 * 60 * 1000;

  /**
   * يحجز موافقةً معتمدة لإصدار فاتورة K-Net ويستهلكها.
   *
   * لا يُقبل إلا طلب موافقةٍ في مخزن الطلب الحالي (صندوق العرض لا يرى موافقات
   * المؤسسة ولا العكس)، حالته «معتمَد»، إجراؤه إصدار فاتورة، مبلغه هو المبلغ
   * المطلوب، وطالبه هو الطالب إن ذُكر، لم يُستهلك، وقراره في آخر 24 ساعة.
   */
  private static claimInvoiceApproval(
    args: Record<string, any>,
    amount: number,
  ): { ok: boolean; reason?: string; approvalId?: string; release: () => void } {
    const noop = () => undefined;
    const token = typeof args.approvalToken === "string" ? args.approvalToken.trim() : "";
    if (!token) return { ok: false, release: noop };
    const refuse = (reason: string) => ({ ok: false, reason, release: noop });
    const appr = db.approvalRequests.find((candidate) => candidate.id === token);
    if (!appr) return refuse("رمز الموافقة لا يطابق طلب موافقة في هذه المؤسسة.");
    if (appr.status !== "approved") return refuse("طلب الموافقة لم يُعتمد.");
    if (!String(appr.actionName || "").includes("issuePaymentInvoice")) return refuse("طلب الموافقة لا يخصّ إصدار فاتورة.");
    if (appr.consumedAt) return refuse("استُعملت هذه الموافقة من قبل.");
    const payload = (appr.payload || {}) as Record<string, unknown>;
    const approvedAmount = Number(payload.amountKwd ?? payload.tuitionFee ?? payload.totalTuitionKwd);
    if (!Number.isFinite(approvedAmount) || approvedAmount !== amount) return refuse("المبلغ لا يطابق المبلغ المعتمَد.");
    /* الموافقة لمن طلبها وحده: رمزٌ مسرَّب أو معرّفٌ مرئيّ لا يفيد غيره. */
    const requester = requestAccount.getStore();
    if (!appr.requestedBy || !requester || appr.requestedBy !== requester.id) return refuse("هذه الموافقة مرتبطة بحسابٍ آخر.");
    /* الاسم إلزامي ومطابق تماماً، وبقية الوسائط بالبصمة. */
    const approvedPayee = typeof payload.studentName === "string" ? payload.studentName.trim() : "";
    if (!approvedPayee || approvedPayee !== String(args.studentName ?? "").trim()) return refuse("اسم الطالب لا يطابق الموافقة.");
    if (typeof payload.argsHash !== "string" || payload.argsHash !== this.invoiceArgsHash(args, amount)) return refuse("وسائط الاستدعاء لا تطابق ما اعتُمد.");
    const decidedAt = Date.parse(String((appr.decisionRecord as Record<string, unknown> | undefined)?.decidedAtIso || ""));
    if (!Number.isFinite(decidedAt) || Date.now() - decidedAt > this.INVOICE_APPROVAL_TTL_MS) return refuse("انتهت صلاحية الموافقة.");
    appr.consumedAt = new Date().toISOString();
    /* لا يضيع الاستهلاك بإعادة تشغيلٍ قبل الدورة التالية فتُستعمل الموافقة ثانية. */
    persistence.flush();
    return {
      ok: true,
      approvalId: appr.id,
      release: () => { delete appr.consumedAt; persistence.flush(); },
    };
  }

  // Execute MCP Tool directly
  public static async executeTool(
    toolName: string,
    args: Record<string, any>
  ): Promise<McpToolExecutionRecord> {
    const start = Date.now();
    const idempotencyKey = `idem_mcp_${toolName}_${Date.now()}`;
    const tool = this.tools.find((t) => t.name === toolName);

    let result: any = null;
    let status: "success" | "error" = "success";
    let policyCode: string | undefined = undefined;
    let requiresApproval = false;

    try {
      if (toolName === "sis_check_seats") {
        const grade = args.grade || "KG2";
        const connRes = await ConnectorLayer.checkSeatAvailability(grade, idempotencyKey);
        result = connRes.data;
      } else if (toolName === "sis_get_tuition_fees") {
        const grade = args.grade || "KG2";
        const connRes = await ConnectorLayer.getAuthoritativeTuition(grade, idempotencyKey);
        result = connRes.data;
      } else if (toolName === "sis_reserve_seat") {
        result = {
          status: "HELD_PENDING_DOCUMENTS",
          reservedGrade: args.grade || "KG2",
          studentName: args.studentName,
          expiresInHours: args.holdDurationHours || 48,
          reservationReference: `HOLD-${Math.floor(1000 + Math.random() * 9000)}`,
        };
      } else if (toolName === "ocr_verify_civil_id") {
        const connRes = await ConnectorLayer.verifyCivilId(args, idempotencyKey);
        result = connRes.data;
      } else if (toolName === "calendar_book_tour") {
        const connRes = await ConnectorLayer.bookCampusTour(
          { studentName: args.studentName, preferredTime: args.preferredTime },
          idempotencyKey
        );
        result = connRes.data;
      } else if (toolName === "knet_create_invoice") {
        const amount = Number(args.amountKwd) || 1500;
        // Evaluate deterministic policy
        const policyCheck = PolicyEngine.evaluateAction(
          "issuePaymentInvoice",
          { tuitionFee: amount },
          "employee"
        );

        /*
         * رمز الموافقة يُتحقَّق منه، لا يُكتفى بوجوده.
         *
         * كان أي نصٍّ غير فارغ في `approvalToken` يتجاوز POL-FIN-02 — بل كان
         * مثال الأداة نفسه يحمل رمزاً جاهزاً. صار الرمز معرّفَ طلب موافقةٍ في
         * مخزن هذا الطلب: معتمَد، للمبلغ نفسه (وللطالب نفسه إن ذُكر)، لم
         * يُستعمل، ولم تمضِ على قراره 24 ساعة. ويُستهلك مرة واحدة.
         */
        const approval = policyCheck.requiresApproval ? this.claimInvoiceApproval(args, amount) : null;
        if (policyCheck.requiresApproval && !approval?.ok) {
          requiresApproval = true;
          policyCode = policyCheck.reasonCode;
          /* رمزٌ مرفوض لا يفتح طلباً ثانياً؛ استدعاءٌ بلا رمز يفتحه (أو يعيد المنتظر نفسه). */
          const opened = args.approvalToken ? undefined : await this.approvalGate?.({
            args, amount, reasonCode: policyCheck.reasonCode, reasonDescription: policyCheck.reasonDescription, requiredRole: policyCheck.requiredRole,
          });
          result = {
            ...(opened?.id ? { approvalRequestId: opened.id, next: "بعد اعتماده أعد الاستدعاء بـapprovalToken = approvalRequestId." } : {}),
            ...(opened?.note ? { approvalNotOpened: opened.note } : {}),
            status: "PAUSED_PENDING_APPROVAL",
            reason: `المبلغ (${amount} د.ك) يتجاوز حد العمل الذاتي (50 د.ك). يتطلب موافقة المدير المالي قبل استخراج رابط K-Net.`,
            policyApplied: policyCheck.reasonCode,
            requiredApprover: policyCheck.requiredRole,
            ...(approval?.reason ? { approvalTokenRejected: approval.reason } : {}),
          };
        } else {
          try {
            const connRes = await ConnectorLayer.createApplicationRecord(args, idempotencyKey);
            result = connRes.data;
          } catch (error) {
            /* لم يصدر شيء: الموافقة تعود صالحة لمحاولةٍ ثانية. */
            approval?.release();
            throw error;
          }
          if (approval?.approvalId) result = { ...result, approvalId: approval.approvalId };
        }
      } else if (toolName === "brain_query_policies") {
        const code = args.policyCodeOrTopic || "POL-FIN-02";
        result = {
          code,
          title: "سياسة الحوكمة المالية والصلاحيات",
          riskLevel: "medium",
          effectiveDate: "2025-09-01",
          rules: [
            "المعاملات حتى 50 د.ك: عمل ذاتي بالكامل (تنفيذ آلي)",
            "المعاملات أكثر من 50 د.ك: موافقة صريحة من نورة خالد (مديرة القبول)",
            "أي خصم إضافي غير أشقاء: موافقة المدير العام",
          ],
          provenance: "لائحة أكاديمية المستقبل المعتمدة 2026",
        };
      } else if (!tool) {
        /* أداةٌ غير مسجّلة لا «تنجح»: كان أي اسمٍ — حتى كائنٌ فارغ — يُسجَّل نجاحاً. */
        status = "error";
        result = { error: `أداة غير معروفة: ${String(toolName)}` };
      } else {
        // Fallback for custom or external MCP tools
        result = {
          message: `External MCP tool ${toolName} executed successfully in sandbox container.`,
          receivedArguments: args,
          status: "executed",
        };
      }
    } catch (err: any) {
      status = "error";
      result = { error: err.message || "Execution error" };
    }

    const latencyMs = Date.now() - start;

    const record: McpToolExecutionRecord = {
      id: `exec_mcp_${Date.now()}`,
      timestamp: new Date().toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" }),
      toolName,
      serverName: tool?.serverName || "MCP Server",
      parameters: args,
      result,
      latencyMs,
      status,
      idempotencyKey,
      policyCode,
      requiresApproval,
      /*
       * التنفيذ يمرّ بطبقة الموصلات، وهي محاكاة لا تُخرج طلب شبكة. والسجلّ
       * يقولها: سطرٌ لا يذكرها يُقرأ بعد شهر إثباتاً أن النظام فعل شيئاً في
       * الخارج — وهو أخطر ما يُترك في سجلٍّ يُراجَع.
       */
      simulated: true,
    };

    // Keep last 30 executions
    this.recentExecutions.unshift(record);
    if (this.recentExecutions.length > 30) {
      this.recentExecutions.pop();
    }

    // Log to immutable audit log
    db.logAudit({
      actorType: "ai",
      actorName: `MCP Client (${toolName})`,
      action: `MCP_TOOL_CALL: ${toolName}`,
      policyCode: policyCode || "MCP-PROTOCOL-CALL",
      provenance: tool?.serverName || "MCP Host",
      risk: requiresApproval ? "high" : "low",
      latencyMs,
      details: `استدعاء أداة بروتوكول سياق النماذج (MCP Tool Call) [${toolName}] بمفتاح عدم تكرار ${idempotencyKey}. النتيجة: ${status}`,
      status: status === "error" ? "intercepted" : requiresApproval ? "warning" : "success",
    });

    return record;
  }
}
