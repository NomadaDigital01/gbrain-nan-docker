#!/bin/bash
# gbrain dream cycle nocturno
# Corre las 8 fases de maintenance del brain + pre-pull del vault de Gitea.
# Las env OPENAI_* son necesarias porque el CLI no respeta provider_base_urls del config.json server-side.
set +e  # antes set -e: cortaba el ciclo si el import del vault fallaba por slug-mismatch
LOG=/var/log/gbrain-dream.log

ts() { date -Is; }

echo "[$(ts)] === START dream cycle ===" >> $LOG

# 1) Pull vault del Gitea
cd /opt/gbrain/vault-mirror
git pull --quiet >> $LOG 2>&1 || echo "[$(ts)] git pull failed" >> $LOG

# 2) Import nuevos archivos (rápido, sin embed)
docker exec gbrain-gbrain-1 sh -c "gbrain import /vault --no-embed" >> $LOG 2>&1

# 3) Embed stale chunks (chunks de notas nuevas/modificadas)
docker exec gbrain-gbrain-1 sh -c "
  OPENAI_API_BASE=http://localhost:4000 \
  OPENAI_BASE_URL=http://localhost:4000 \
  OPENAI_API_KEY=sk-local-912864edcc06c34a29a23cee778710a4 \
  gbrain embed --stale --batch-size 3
" >> $LOG 2>&1

# 4) Extract links del filesystem (encuentra wikilinks nuevos)
docker exec gbrain-gbrain-1 sh -c "gbrain extract links --dir /vault" >> $LOG 2>&1

# 5) Dream cycle — backlinks, extract_facts, recompute, takes, schema-suggest, orphans, purge
docker exec gbrain-gbrain-1 sh -c "
  OPENAI_API_BASE=http://localhost:4000 \
  OPENAI_BASE_URL=http://localhost:4000 \
  OPENAI_API_KEY=sk-local-912864edcc06c34a29a23cee778710a4 \
  gbrain dream --dir /vault
" >> $LOG 2>&1

# 6) Cleanup: si quedó un lock dangling de un run interrumpido previo, gbrain lo libera solo al final.
#    Si no, lo soltamos manualmente con: psql -c "DELETE FROM gbrain_cycle_locks"

echo "[$(ts)] === END dream cycle ===" >> $LOG
