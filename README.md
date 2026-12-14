# clarix-deploy

What runs on the Clarix EC2 host: one Docker Compose stack with Caddy (HTTPS) in front of the frontend and backend on one origin, and the agents service beside them, reachable only inside the Compose network. PostgreSQL is Supabase and Redis is Upstash, so the host keeps no data except Caddy's certificates. The design is in the project's `docs/architecture.md`.

- `compose.yaml`: the services, plus the one-off `migrate` image (profile `tools`).
- `Caddyfile`: `/api/*` to the backend, unbuffered so the live-update streams pass through; `/api/v1/internal/*` is refused; everything else goes to the frontend.
- `versions.env`: the image tags the next deploy runs, and the site address. Committed; it holds no secrets.
- `backend.env`, `agents.env`: the secrets, on the host only. Copy them from the `.example` files; never commit them.
- `deploy.sh`: syncs to `origin/main`, pulls the images, runs the migrations when the backend image changes (stopping if they fail), restarts what changed and waits for the health checks.

## Deploying

Each app repository's CI publishes an image and bumps its tag in `versions.env`; nothing deploys on its own, so changes in several repositories go out together. To deploy, run the **Deploy** workflow by hand (Actions → Deploy → Run workflow), which runs `deploy.sh` on the host over AWS SSM, or run `~/clarix/deploy.sh` on the host as `ubuntu`. To roll back, revert a bump commit and deploy again.

Point the migration's `DATABASE_URL` at Supabase's session pooler or direct connection, never the transaction pooler. Keep the agents at one replica: the background agents run in-process, so a second copy would run them twice.
