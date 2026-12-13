# ─────────────────────────────────────────────────────────────────────────────
# نهج — صورة الإنتاج.
#
# node:24 مطلوب لأن Firebase Firestore الآمن يتطلب Node.js 24.12 أو أحدث؛ كما
# يتضمن `node:sqlite` الذي يستخدمه التخزين.
#
# القاعدة **لا** تُخزَّن داخل الصورة. NAHJ_DATABASE_PATH يجب أن يشير إلى قرص
# دائم مركّب من الخارج (انظر scripts/deploy-vm.sh). بدونه تُكتب الحالة داخل
# الحاوية وتضيع مع أول إعادة نشر.
# ─────────────────────────────────────────────────────────────────────────────
FROM node:24-slim AS builder
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM node:24-slim AS runner
WORKDIR /app
ENV NODE_ENV=production

COPY package*.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY --from=builder /app/dist ./dist
# يقرؤه server/firebase.ts من مجلد العمل وقت التشغيل.
COPY --from=builder /app/firebase-applet-config.json ./firebase-applet-config.json
# فاحص الإعداد يعمل داخل الحاوية على إعداداتها الفعلية:
#   bash scripts/server-env.sh check
COPY --from=builder /app/scripts/verify-env.mjs ./scripts/verify-env.mjs

# مجلد البيانات الافتراضي، ونقطة تركيب القرص الدائم.
ENV NAHJ_DATA_DIR=/var/nahj
RUN mkdir -p /var/nahj && chown -R node:node /var/nahj

EXPOSE 3000
USER node
CMD ["node", "dist/server.cjs"]
