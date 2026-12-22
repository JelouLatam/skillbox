FROM oven/bun:1.3.1@sha256:9c5d3c92b234b4708198577d2f39aab7397a242a40da7c2f059e51b9dc62b408 AS build
WORKDIR /app
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile
COPY . .
RUN bun run typecheck && bun run build
# Runtime dependencies only: Vite, esbuild, Tailwind and TypeScript stay in the build stage.
FROM oven/bun:1.3.1@sha256:9c5d3c92b234b4708198577d2f39aab7397a242a40da7c2f059e51b9dc62b408 AS deps
WORKDIR /app
COPY package.json bun.lock ./
RUN bun install --frozen-lockfile --production
FROM oven/bun:1.3.1@sha256:9c5d3c92b234b4708198577d2f39aab7397a242a40da7c2f059e51b9dc62b408 AS runtime-base
# Pick up Debian security fixes released after the pinned base image.
RUN apt-get update \
  && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --no-install-recommends \
  && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY --from=build /app/src ./src
COPY --from=build /app/bootstrap ./bootstrap
COPY --from=build /app/cli ./cli
COPY --from=build /app/scripts ./scripts
COPY package.json LICENSE ./
RUN mkdir -p /app/data && chown bun:bun /app/data
ENV HOST=0.0.0.0 PORT=4791 NODE_ENV=production
EXPOSE 4791
FROM runtime-base AS fly
# PGlite's initdb peaks above 1GB; running it here lets a small machine only copy the result.
RUN bun -e 'const { PGlite } = await import("@electric-sql/pglite"); await (await PGlite.create("/app/pglite-template")).close()'
ENV SKILLBOX_DATA_DIR=/data/pglite HOME=/home/bun
COPY deploy/fly/start.sh /app/start.sh
CMD ["sh","/app/start.sh"]
FROM runtime-base
USER bun
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 CMD bun -e "fetch('http://127.0.0.1:'+process.env.PORT+'/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"
CMD ["bun","src/server/index.ts"]
