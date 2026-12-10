#!/usr/bin/env bash
# Brings the server to what origin/main of clarix-deploy says: pulls the images in versions.env, runs the
# database migrations when the backend version changes (and stops if they fail), restarts what changed, and
# waits for the services to report healthy. Safe to run again; runs one at a time.
#
# Run as the ubuntu user (its docker login reaches GHCR):  ~/clarix/deploy.sh
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

exec 9>/tmp/clarix-deploy.lock
flock 9

log() { printf '%s  %s\n' "$(date -u +%H:%M:%S)" "$*"; }
dc() { docker compose --env-file versions.env "$@"; }

log "Syncing clarix-deploy to origin/main"
git fetch --quiet origin main
git reset --hard --quiet origin/main
log "At $(git log -1 --format='%h %s')"

for f in backend.env agents.env; do
  [[ -f $f ]] || { log "Missing $f next to compose.yaml"; exit 1; }
done

# shellcheck disable=SC1091
source versions.env
want_backend="ghcr.io/fyp-clarix/clarix-backend:${BACKEND_TAG}"
running_backend=$(docker inspect --format '{{.Config.Image}}' clarix-backend-1 2>/dev/null || true)

log "Pulling frontend ${FRONTEND_TAG}, backend ${BACKEND_TAG}, agents ${AGENTS_TAG}"
dc pull --quiet caddy frontend backend agents

if [[ $running_backend != "$want_backend" ]]; then
  log "Backend changes (${running_backend:-none} -> ${want_backend}): running migrations first"
  dc --profile tools pull --quiet migrate
  dc --profile tools run --rm migrate
fi

log "Starting"
dc up -d --remove-orphans

log "Waiting for health checks"
for _ in $(seq 1 36); do
  states=$(for s in frontend backend agents; do docker inspect --format '{{.State.Health.Status}}' "clarix-$s-1"; done | sort -u | tr '\n' ' ')
  if [[ $states == "healthy " ]]; then
    dc ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}'
    docker image prune --force --filter 'until=72h' >/dev/null
    log "Deployed"
    exit 0
  fi
  if [[ $states == *unhealthy* ]]; then break; fi
  sleep 5
done

log "Not healthy after deploy: ${states}"
dc ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}'
dc logs --tail 40 backend agents frontend
exit 1
