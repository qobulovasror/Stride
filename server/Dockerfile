# Stride server. Migratsiyalar ishga tushishda advisory lock bilan qo'llanadi.
FROM node:24-alpine
WORKDIR /app
ENV NODE_ENV=production
COPY package.json package-lock.json ./
# `tsx` ishga tushirish uchun kerak (loyiha build qadamisiz TypeScript'ni to'g'ridan-to'g'ri ishlatadi).
RUN npm ci --include=dev && npm cache clean --force
COPY tsconfig.json ./
COPY src ./src
COPY migrations ./migrations
USER node
EXPOSE 8787
# Liveness: DB qisqa uzilsa konteyner qayta ishga tushirilmaydi (`/health/ready` — load balancer uchun).
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8787/health || exit 1
# PID 1 — node: SIGTERM to'g'ridan-to'g'ri keladi va graceful shutdown ishlaydi.
CMD ["node", "--import", "tsx", "src/index.ts"]
