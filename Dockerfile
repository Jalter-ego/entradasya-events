# EntradasYa - servicio events (eventos, sectores y cupos)
# Build multi-etapa: se compila con todas las dependencias y la imagen final
# solo lleva el JavaScript compilado y las dependencias de producción.

# ---- Etapa 1: deps (solo dependencias de producción) ------------------------
FROM node:22-alpine AS deps
WORKDIR /app
RUN npm install -g pnpm@12.11.2
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --prod --frozen-lockfile

# ---- Etapa 2: build (todas las dependencias + compilar TypeScript) ----------
FROM node:22-alpine AS build
WORKDIR /app
RUN npm install -g pnpm@12.11.2
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
RUN pnpm install --frozen-lockfile
COPY tsconfig.json ./
COPY src ./src
RUN pnpm build

# ---- Etapa 3: runtime (la imagen que se ejecuta) ----------------------------
FROM node:22-alpine
ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=3002 \
    EVENTS_STORAGE_DIR=/data/event-covers
WORKDIR /app

COPY --from=deps /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY package.json ./

# Carpeta de portadas: montar un volumen aquí para que persistan.
RUN mkdir -p /data/event-covers && chown -R node:node /data
USER node

# Informativo: el servicio escucha en PORT (3002 por defecto).
EXPOSE 3002

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD wget -qO- "http://127.0.0.1:${PORT}/health" || exit 1

CMD ["node", "dist/server.js"]
