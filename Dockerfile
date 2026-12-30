# syntax=docker/dockerfile:1
# 👑 Ɗaɳƙ Ɗoɱaiɳ: the return of Hack & Slash    [ https://www.DDgame.us ]
# Dockerfile authored by: Robert Hurst <theflyingape@gmail.com>
#
# docker build -t dankdomain .
# docker build --target debug -t dankdomain:debug .

# ---------------------------------------------------------------------------
# Stage 1: Build TypeScript, Webpack bundle, and native Node addons
# ---------------------------------------------------------------------------
FROM node:lithium-trixie AS builder

ENV TARGET=/usr/games/dankdomain
ENV npm_config_loglevel=warn
WORKDIR ${TARGET}

# Install dependencies first for optimal Docker layer caching.
# --ignore-scripts skips root postinstall/prepare (local-install.sh);
# explicit npm rebuild compiles native addons without running root prepare.
COPY package.json .npmrc ./
RUN npm install --ignore-scripts && npm rebuild node-pty better-sqlite3

# Copy build configs, TypeScript sources, and game assets
COPY tsconfig.json webpack.config.js ./
COPY src ./src
COPY game ./game

# Normalize shell script line endings (Windows-safe), set executable bit,
# and restore the today.txt symlink (Windows / core.symlinks=false checkouts)
RUN sed -i 's/\r$//' game/*.sh && chmod +x game/*.sh \
    && ln -sf ../../files/tavern/today.txt game/portal/static/today.txt

# Compile TypeScript (src -> game) and bundle browser client (webpack)
RUN npm run build && rm -f game/tsconfig.tsbuildinfo

# ---------------------------------------------------------------------------
# Stage 2 (optional): Debug target with TypeScript & Webpack source maps
# ---------------------------------------------------------------------------
FROM builder AS debug

ENV NODE_ENV=development \
    LANG=C.UTF-8 \
    TERM=xterm-256color

RUN npx tsc -p tsconfig.json --sourceMap \
    && npx webpack --mode development --devtool source-map \
    && rm -f game/tsconfig.tsbuildinfo \
    && mkdir -p game/users game/files/tavern game/files/user \
    && chown -R node:node ${TARGET}

USER node

EXPOSE 1939 1986 9229
STOPSIGNAL SIGINT

CMD ["node", "--inspect=0.0.0.0:9229", "game/portal/app"]

# ---------------------------------------------------------------------------
# Stage 3: Prune devDependencies and verify native addons offline
# ---------------------------------------------------------------------------
FROM builder AS prod

# Prune devDependencies offline without querying the registry or altering addons,
# drop webpack entry artifact & non-Linux native prebuilds/build sources,
# and fail fast if any required native addon cannot load.
RUN npm prune --omit=dev --ignore-scripts --offline --no-audit \
    && rm -rf game/portal/client.js \
              node_modules/node-pty/prebuilds \
              node_modules/node-pty/deps \
              node_modules/node-pty/third_party \
              node_modules/better-sqlite3/deps \
    && chmod -R go-w package.json node_modules game \
    && node -e "require('node-pty'); require('better-sqlite3'); require('net-keepalive')"

# ---------------------------------------------------------------------------
# Stage 4: Minimal production runtime (default target)
# ---------------------------------------------------------------------------
FROM node:lithium-trixie-slim AS runtime

LABEL org.opencontainers.image.title="Dank Domain" \
      org.opencontainers.image.description="Dank Domain: the return of Hack & Slash" \
      org.opencontainers.image.url="https://www.DDgame.us" \
      org.opencontainers.image.source="https://github.com/theflyingape/dankdomain" \
      org.opencontainers.image.authors="Robert Hurst <theflyingape@gmail.com>"

ENV TARGET=/usr/games/dankdomain \
    NODE_ENV=production \
    LANG=C.UTF-8 \
    TERM=xterm-256color

WORKDIR ${TARGET}

# Copy runtime artifacts owned by root:root (read-only to non-root USER node)
COPY --from=prod ${TARGET}/package.json ./
COPY --from=prod ${TARGET}/node_modules ./node_modules
COPY --from=prod ${TARGET}/game ./game

# Ensure only mutable runtime state paths are writable by the non-root user
RUN mkdir -p game/users game/files/tavern game/files/user \
    && chown node:node game/files game/files/announcement.txt \
    && chown -R node:node game/users game/files/tavern game/files/user

USER node

EXPOSE 1939 1986
STOPSIGNAL SIGINT

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD ["node", "-e", "const fs=require('fs'),net=require('net');let n={address:'0.0.0.0',web:true,ws:1939,telnet:true,socket:1986};try{Object.assign(n,JSON.parse(fs.readFileSync('game/etc/network.json','utf8')))}catch{}const host=(n.address&&n.address!=='0.0.0.0'&&n.address!=='::')?n.address:'127.0.0.1';const port=n.web?n.ws:n.socket;const s=net.connect(port,host);s.setTimeout(3000,()=>{s.destroy();process.exit(1)});s.on('connect',()=>{s.destroy();process.exit(0)});s.on('error',()=>process.exit(1))"]

CMD ["node", "game/portal/app"]
