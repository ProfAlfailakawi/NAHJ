# «حسابٌ واحد» — الدخول بحساب أبل أو قوقل المربوط

> منقول من مِراس (#400) وschedule-kw (#712، #716–#722) ومكيَّف لمصادقة نهج (جلسات SQLite، كعكة `nahj_session` HttpOnly ورمز CSRF مزدوج).
> الخادم: `server/identityLinks.ts` و`server/identityStore.ts` و`server/identityWiring.ts` · المشترك: `src/lib/linkedSignIn.ts` · الواجهة: `src/components/LinkedSignIn.tsx` و`src/lib/linkedSignInClient.ts` · iPhone: `apple/ios/App/App/IdentitySheet.swift` و`Screens/Logic/IdentitySheetLogic.swift`.

## النموذج

1. الحسابات لا تُنشأ من هنا أبداً. ينشئها المشرف من صفحة الحسابات، أو تُنشأ في التهيئة الأولى، كما هو الحال.
2. صاحب الحساب، بعد دخوله بكلمة المرور، يفتح «الحسابات» ← «الدخول بحساب أبل أو قوقل» ← «ربط».
3. بعدها يدخل من شاشة الدخول بزرّ «الدخول بحساب أبل/قوقل» بلمسة.
4. حسابا **المالك والمشرف** لا يُربطان: يدخلان بكلمة المرور وحدها. لا يبدأ لهما ربط، وأي ربطٍ قديمٍ لهما يُرفض عند الدخول «غير مربوط».
5. هوية غير مربوطة تُرفض برسالة «غير مربوط» ولا تُنشئ حساباً، **حتى لو حمل رمزها بريد المالك (`NAHJ_OWNER_EMAIL`) أو بريد التهيئة (`NAHJ_ADMIN_EMAIL`)**: الربط بمعرّف الهوية (`sub`) المجزّأ وحده، والبريد لا يُستعمل لأي قرار، ولا يُكتب في جدول الحسابات.
6. **أزرار شاشة الدخول مخفية ما لم يكن على هذا الجهاز ربط** (قرار المالك): علامة محلية في localStorage (`nahj.linkedProviders`) هي مصفوفة JSON بأسماء المزوّدين وحدها (`"apple"`/`"google"`)، لا معرّف ولا بريد ولا `sub` ولا رمز. تُضبط بعد ربطٍ ناجح وبعد دخولٍ مربوطٍ ناجح وكلما حُمّلت روابط المستخدم الداخل، ويُحذف المزوّد بعد إلغاء ربطه، وتُمحى إذا عادت القائمة فارغة. الزرّ يظهر لمزوّدٍ فعّله الخادم **و**في العلامة؛ وتتبعها ورقة iPhone كذلك. قسم الربط في صفحة الحسابات يبقى ظاهراً للداخل. قواعد الخادم لم تتغيّر.
7. **حسابٌ لا يُسمح له بالربط لا يرى واجهة الربط** (قرار المالك): المالك والمشرف وأي دورٍ يرفضه الخادم وصندوق العرض يرون جملة واحدة على الأكثر، بلا عنوان ولا صفوف ولا ورقة. ولا يُعرض زرّ «ربط» معطّل أبداً: الصفّ إما بزرٍّ يعمل أو لا يُعرض (`linkSectionView`).
8. الحوكمة: الجلسة المربوطة هي جلسة نهج العادية بدور الحساب نفسه. الربط لا يغيّر دوراً ولا صلاحية ولا سلّم موافقات ولا سير عمل.

## لماذا بلا Firebase Auth

نهج يصدر جلساته بنفسه (`server/auth.ts`) بحرّاسٍ لا يعرفها Firebase: الحساب الموقوف، القفل المؤقت بعد المحاولات الفاشلة، صندوق العرض. لذلك:

- نتحقق من رمز الهوية (ID token) بمكتبة `jose` على مفاتيح المزوّد المنشورة (JWKS): RS256 فقط، المُصدِر، الجمهور، `azp`، عمر أقصى 15 دقيقة، و`nonce`.
- الدخول الناجح يمرّ بـ`issueLinkedSession` الذي يطبّق حرّاس الدخول نفسها (موقوف/مقفل) ثم يصدر جلسة نهج العادية؛ الردّ هو ردّ `/api/auth/login` حرفياً.

## التدفّق في المتصفح

1. `POST /api/auth/identity/{signin|link}/start` ← رابط المزوّد + `bind` (سرٌّ لهذا التبويب في sessionStorage؛ Firebase Hosting يحذف كل كعكة عدا `__session`، فلا كعكة ربط).
2. قوقل: `response_type=id_token`، `response_mode=fragment`. أبل: `response_type=code id_token`، `response_mode=fragment`، بلا نطاقات (الـcode لا يُبدَّل أبداً، فلا سرّ عميل).
3. صفحة العودة `GET /api/auth/identity/{provider}/return` تقرأ «#» وتمحوه، وترسل الرمز إلى `POST …/complete` مع `bind`. CSP صارمة، سكربت من الأصل نفسه فقط، `no-store`.
4. الخادم يعيد تذكرة لمرة واحدة (دقيقتان) وتوجيهاً إلى `/app?idp=continue`؛ الصفحة تصرفها بـ`/redeem` (دخول) أو `/link/confirm` (ربط، بجلسة صاحب الحساب نفسه ورمز CSRF).

## تطبيق iPhone (iOS 17.4+)

الصفحة تولّد verifier وتسجّل challenge = SHA-256 لدى الخادم، ثم تطلب من التطبيق (`webkit.messageHandlers.nahjIdentity`) فتح ورقة `ASWebAuthenticationSession` على `/api/auth/identity/app/start?challenge=…`. الورقة تنتهي على `https://nahj-os.web.app/app-handoff/done#code=…` (لا يستقبله إلا تطبيقنا بفضل `webcredentials:nahj-os.web.app`). الكود لا يُصرف إلا مع الـverifier.

- iOS أقدم من 17.4 وAndroid وتطبيق Mac: لا أزرار. الحسابات المربوطة تعمل من المتصفح.

## خصائص الأمان

| الخاصية | أين |
|---|---|
| قائمة مسارات حرفية (13) يقارنها اختبار بما سُجّل | `IDENTITY_ROUTES` |
| `state` لمرة واحدة ومربوط بالتبويب (`bind`)، و`nonce` في الرمز | `complete` |
| الربط يحتاج جلسة نهج ورمز CSRF؛ وكلمة المرور إن مضى على الدخول أكثر من 10 دقائق، بعدّاد خاطئٍ ذرّي (5 في الدقيقة) | `link/start` |
| لا ربط في صندوق العرض، ولا لحسابَي المالك والمشرف | `link/start`، `isLinkable` |
| هوية واحدة لحساب واحد، وحساب أبل/قوقل واحد لكل حساب | `link/confirm` |
| تغيير كلمة المرور (بنفسه أو من المشرف) وطلب الحذف وإتمامه تُسقط الربط **قبل** الكتابة، فإن فشل الإسقاط فشلت العملية (فشلٌ مغلق) | `revokeIdentityLinksForAccount` في `auth.ts` و`accountDeletion.ts` |
| طلبات POST/DELETE من الصفحة نفسها فقط (`Sec-Fetch-Site`/`Origin`) | `sameOriginOnly` |
| لا رمز ولا `sub` ولا تذكرة ولا بريد مزوّد في السجلات أو سجل الأثر | اختبار التسرّب |
| المخزَّن: `sha256(provider|sub)` وبريد مقنّع للعرض فقط | جدول `identity_links` |

الحالة العابرة (التدفّقات والتذاكر) في ذاكرة العملية؛ صحيح لأن خدمة `nahj` تعمل بنسخة واحدة (`max 1`). إن زاد العدد يجب نقلها إلى مخزن مشترك. الروابط نفسها في SQLite فتنتقل مع مرآة Neon.

## الإعداد (يقوم به المالك)

متغيّرات البيئة على خدمة Cloud Run `nahj` (المنطقة `europe-west2`، المشروع `nahj-a27a4`):

| المتغيّر | القيمة |
|---|---|
| `IDENTITY_GOOGLE_CLIENT_ID` | معرّف عميل قوقل من نوع «Web application» |
| `IDENTITY_APPLE_SERVICES_ID` | Services ID لـSign in with Apple |
| `IDENTITY_EXTRA_ORIGINS` | اختياري: أصول https إضافية مفصولة بفواصل |

ما يُسجَّل لدى المزوّدَين:

- قوقل — Authorized JavaScript origins: `https://nahj-os.web.app` · Authorized redirect URIs: `https://nahj-os.web.app/api/auth/identity/google/return`
- أبل — Services ID مربوط بالمعرّف الأساسي `com.dralfailakawi.nahj` (الفريق `55V8UB9X3H`) · Domains: `nahj-os.web.app` · Return URLs: `https://nahj-os.web.app/api/auth/identity/apple/return`

مزوّدٌ متغيّره غير معيّن يبقى مطفأً: زرّه مخفي ومساراته ترفض.

## الاختبارات

- `server/identityLinks.test.ts` — المسارات على Express حقيقي بمفاتيح RSA محلية.
- `server/identityWiring.test.ts` — على قاعدة نهج الحقيقية: بريد المالك/المشرف لا يمنح شيئاً، الدور لا يتغيّر، والإسقاط عند كلمة المرور والحذف.
- `server/linkedSignInClient.test.ts` — منطق الواجهة.
- `apple/NativeTests/Tests/NativeCoreTests/IdentitySheetTests.swift` — منطق ورقة iPhone (`swift test`).
