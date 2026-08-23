#!/bin/bash
# Sync vault del Gitea al LXC + (opcional) re-import.
# Hourly: solo git pull
# Daily (run con --import): pull + import nuevos + embed stale
set -e
LOG=/var/log/gbrain-sync-vault.log
cd /opt/gbrain/vault-mirror

# Pull
before=$(git rev-parse HEAD)
git pull --quiet
after=$(git rev-parse HEAD)

if [ "$before" = "$after" ]; then
  echo "[$(date +%FT%T)] no changes" >> $LOG
  exit 0
fi

# Hay cambios — log y opcionalmente re-import
echo "[$(date +%FT%T)] new HEAD $after (was $before)" >> $LOG
git log --oneline $before..$after >> $LOG

if [ "$1" = "--import" ]; then
  echo "[$(date +%FT%T)] running gbrain import + embed" >> $LOG
  docker exec gbrain-gbrain-1 sh -c "gbrain import /vault --no-embed 2>&1" >> $LOG 2>&1 || true
  docker exec \
    -e OPENAI_API_BASE=http://localhost:4000 \
    -e OPENAI_BASE_URL=http://localhost:4000 \
    -e OPENAI_API_KEY="sk-local-912864edcc06c34a29a23cee778710a4" \
    gbrain-gbrain-1 sh -c "gbrain embed --stale --batch-size 32 2>&1" >> $LOG 2>&1
  echo "[$(date +%FT%T)] import+embed complete" >> $LOG
fi
