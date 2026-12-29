# syntax=docker/dockerfile:1
# 👑 Ɗaɳƙ Ɗoɱaiɳ: the return of Hack & Slash    [ https://www.DDgame.us ]
# Dockerfile authored by: Robert Hurst <theflyingape@gmail.com>
#
# docker build -t dankdomain .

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

# Normalize shell script line endings (Windows-safe) and ensure executable bit
RUN sed -i 's/\r$//' game/*.sh && chmod +x game/*.sh

# Compile TypeScript (src -> game) and bundle browser client (webpack)
RUN npm run build && rm -f game/tsconfig.tsbuildinfo

# Prune devDependencies while keeping compiled native addons intact
RUN npm prune --omit=dev --ignore-scripts

# ---------------------------------------------------------------------------
# Stage 2: Minimal production runtime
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

# Copy only runtime artifacts from the builder stage
COPY --from=builder --chown=node:node ${TARGET}/package.json ./
COPY --from=builder --chown=node:node ${TARGET}/node_modules ./node_modules
COPY --from=builder --chown=node:node ${TARGET}/game ./game

# Ensure runtime state directories exist and are writable by the non-root user
RUN mkdir -p game/users game/files/tavern game/files/user \
    && chown -R node:node game/users game/files/tavern game/files/user

USER node

EXPOSE 1939 1986
STOPSIGNAL SIGINT

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD ["node", "-e", "require('net').connect(1939, '127.0.0.1').on('connect', () => process.exit(0)).on('error', () => process.exit(1))"]

CMD ["node", "game/portal/app"]
