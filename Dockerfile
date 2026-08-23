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

# Install gbrain from GitHub — clone + local bun install + symlink.
# NOTE: `bun install -g github:garrytan/gbrain` hits a bun DependencyLoop bug on
# current gbrain (>=0.42.x), so we clone + `bun install` locally + symlink the bin.
# Pinned to a specific tag for reproducibility (bump el tag de abajo para actualizar).
# v0.46.28.0 - megawave: 111 fixes en retrieval, sync, cycle, jobs, doctor (bump el tag para actualizar)
RUN git clone --depth 1 --branch v0.46.28.0 https://github.com/garrytan/gbrain /opt/gbrain-app \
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
