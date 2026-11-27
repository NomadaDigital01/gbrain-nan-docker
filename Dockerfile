FROM oven/bun:1

# Install Python 3 + pip for LiteLLM + PostgreSQL + pgvector
RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 \
    python3-pip \
    python3-venv \
    curl \
    git \
    nginx \
    postgresql-17 \
    postgresql-17-pgvector \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /etc/nginx/sites-enabled/default

# Install LiteLLM proxy globally
RUN pip3 install --break-system-packages 'litellm[proxy]'

# LiteLLM's user_api_key_auth() needs a connected DB (Prisma) even for
# master-key-only auth in this litellm version -- without it EVERY chat call
# through subagent/extract_atoms/think tiers fails with "No connected db"
# (broken since 2026-09-13, root-caused + fixed 2026-09-24). litellm[proxy]
# does NOT bundle prisma; litellm[extra_proxy]'s pinned range (>=0.11.0,<1.0)
# resolves to the newest match (0.15.0) via pip, which throws
# "'Prisma' object has no attribute '_Prisma__engine'" against this litellm
# version's usage -- pin 0.11.0 explicitly, verified working end-to-end.
# libatomic1 is required by the Node binary the Prisma CLI downloads on first use.
RUN apt-get update && apt-get install -y --no-install-recommends libatomic1 \
    && rm -rf /var/lib/apt/lists/*
RUN pip3 install --break-system-packages 'prisma==0.11.0' psycopg2-binary
RUN DATABASE_URL="postgresql://postgres:postgres@127.0.0.1:5432/litellm" \
    prisma generate --schema=/usr/local/lib/python3.13/dist-packages/litellm/proxy/schema.prisma

# Install gbrain from GitHub — clone + local bun install + symlink.
# NOTE: `bun install -g github:garrytan/gbrain` hits a bun DependencyLoop bug on
# current gbrain (>=0.42.x), so we clone + `bun install` locally + symlink the bin.
# Pinned to a specific tag for reproducibility (bump el tag de abajo para actualizar).
# v0.60.778.0 - upgrade 2026-11-27 (claude-casa, pedido via Hermes con OK de Miguel) desde v0.60.759.0. (bump el tag para actualizar)
RUN git clone --depth 1 --branch v0.60.778.0 https://github.com/garrytan/gbrain /opt/gbrain-app \
    && cd /opt/gbrain-app \
    && bun install \
    && ln -sf /opt/gbrain-app/src/cli.ts /usr/local/bin/gbrain \
    && chmod +x /usr/local/bin/gbrain

# Copy LiteLLM config and anthropic shim
COPY litellm/config.yaml /etc/gbrain/litellm/config.yaml
COPY litellm/anthropic-shim.ts /etc/gbrain/litellm/anthropic-shim.ts

# Copy nginx config
COPY nginx.conf /etc/nginx/conf.d/default.conf

# Copy entrypoint
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

# Expose ports
# 80 - nginx (reverse proxy)
# 4000 - LiteLLM proxy
# 4001 - Anthropic shim
# 3131 - gbrain serve --http (direct, not exposed to host)
EXPOSE 80 4000 4001 3131

# Default command: gbrain serve --http
CMD ["gbrain", "serve", "--http"]

ENTRYPOINT ["docker-entrypoint.sh"]
