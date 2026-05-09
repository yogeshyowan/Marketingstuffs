# syntax=docker/dockerfile:1.7

# ─────────────────────────────────────────────────────────────
# Stage 1 — install all workspace deps (with dev deps)
# ─────────────────────────────────────────────────────────────
FROM node:24-bookworm-slim AS deps
RUN apt-get update && apt-get install -y --no-install-recommends python3 make g++ ca-certificates && rm -rf /var/lib/apt/lists/*
RUN corepack enable && corepack prepare pnpm@10.26.1 --activate
WORKDIR /repo

COPY pnpm-workspace.yaml pnpm-lock.yaml package.json .npmrc ./
COPY tsconfig.base.json tsconfig.json ./
COPY artifacts/api-server/package.json           artifacts/api-server/package.json
COPY artifacts/gravitywrite-clone/package.json   artifacts/gravitywrite-clone/package.json
COPY artifacts/mockup-sandbox/package.json       artifacts/mockup-sandbox/package.json
COPY lib/api-client-react/package.json           lib/api-client-react/package.json
COPY lib/api-spec/package.json                   lib/api-spec/package.json
COPY lib/api-zod/package.json                    lib/api-zod/package.json
COPY lib/db/package.json                         lib/db/package.json
COPY lib/integrations-openai-ai-react/package.json   lib/integrations-openai-ai-react/package.json
COPY lib/integrations-openai-ai-server/package.json  lib/integrations-openai-ai-server/package.json
COPY lib/integrations-openrouter-ai/package.json     lib/integrations-openrouter-ai/package.json
COPY scripts/package.json                        scripts/package.json

RUN --mount=type=cache,id=pnpm,target=/root/.local/share/pnpm/store \
    pnpm install --frozen-lockfile

# ─────────────────────────────────────────────────────────────
# Stage 2 — build the API server bundle
# ─────────────────────────────────────────────────────────────
FROM deps AS build-api
COPY . .
RUN pnpm --filter @workspace/api-server run build

# ─────────────────────────────────────────────────────────────
# Stage 3 — build the frontend static bundle
# ─────────────────────────────────────────────────────────────
FROM deps AS build-web
COPY . .
ENV PORT=24339
ENV BASE_PATH=/
RUN pnpm --filter @workspace/gravitywrite-clone run build

# ─────────────────────────────────────────────────────────────
# Stage 4 — minimal API runtime image
# ─────────────────────────────────────────────────────────────
FROM node:24-alpine AS api
WORKDIR /app
ENV NODE_ENV=production
ENV PORT=8080
COPY --from=build-api /repo/artifacts/api-server/dist ./dist
EXPOSE 8080
CMD ["node", "--enable-source-maps", "dist/index.mjs"]

# ─────────────────────────────────────────────────────────────
# Stage 5 — nginx serving the frontend + proxying /api
# ─────────────────────────────────────────────────────────────
FROM nginx:1.27-alpine AS web
COPY --from=build-web /repo/artifacts/gravitywrite-clone/dist/public /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80
