# Site maintenance notice

## Operator CLI and API (independent of Blob availability)

Run from this repository using Node 22 or later:

```powershell
node scripts/maintenance-control.cjs status
node scripts/maintenance-control.cjs off
node scripts/maintenance-control.cjs on
node scripts/maintenance-control.cjs auto
```

`status` is public and needs no credentials. Changes require a Vercel access token already configured locally in `VERCEL_TOKEN`, with permission to manage this project and deploy it. Never commit the token or pass it as a command argument. The CLI is scoped to the existing `suho-angel` project and team. It updates only the production `SITE_MAINTENANCE_MODE` setting and redeploys the currently live release, waits up to ten minutes and verifies the public flag. A failed or timed-out deployment may leave a setting saved for the next deployment; the command reports failure rather than claiming the site changed.

`on` / `off` take priority over stored admin settings, even after Blob recovery. `auto` restores the existing admin setting and legacy environment fallback. While operator control is active, management-page toggles return HTTP 409 instead of falsely reporting success. These changes require a new deployment; they are not instant runtime toggles.

The CLI uses the authenticated [Vercel REST API](https://vercel.com/docs/rest-api):

1. `GET https://api.vercel.com/v13/deployments/suho-angel.vercel.app?teamId=team_Relow1gPP5LWr7E0T1xJtHgr` to identify and verify the live project/release.
2. `POST https://api.vercel.com/v10/projects/prj_ktZmDdjPDkJuCzt2NC1LHBB10ubX/env?teamId=team_Relow1gPP5LWr7E0T1xJtHgr&upsert=true` with JSON `{"key":"SITE_MAINTENANCE_MODE","value":"off","type":"plain","target":["production"]}` (value is `on`, `off` or `auto`).
3. `POST https://api.vercel.com/v13/deployments?teamId=team_Relow1gPP5LWr7E0T1xJtHgr` with JSON `{"name":"suho-angel","project":"prj_ktZmDdjPDkJuCzt2NC1LHBB10ubX","target":"production","deploymentId":"<verified live deployment ID>"}`.
4. Poll the returned deployment ID until READY and production alias assignment, then check public `GET https://suho-angel.vercel.app/api/maintenance`.

Vercel requests use `Authorization: Bearer <token>` and JSON POST bodies use `Content-Type: application/json`. The public status endpoint remains read-only; unauthenticated callers cannot switch the site. Do not send Vercel access tokens to the application endpoint. When Blob and admin sessions work, the existing application API also accepts authenticated `POST /api/community` with `{"action":"pwa_admin_maintenance","active":false}`, the original upstream bearer token and `X-Community-Session`; it applies only in `auto` mode.

## Legacy environment fallback

Set `SITE_MAINTENANCE=true` in the production Vercel server environment to enable the entry notice. Set `SITE_MAINTENANCE=false` (or remove it) to disable. Vercel environment changes require a new deployment to take effect. Keep the normal build as the default; use this only for planned service maintenance, not every code edit.

- New entries/reloads check GET /api/maintenance before loading Flutter.
- A positive active flag opens maintenance.html. The flag exposes no private configuration.
- The notice's retry button returns to the app only after an explicit active:false response.
- An already-open shift is not redirected. No local storage is cleared and no work/checkout API is called.
- Offline or failed status checks at app entry allow the existing app shell to load, preserving offline recovery. This is an availability notice, not a security access control or a backend write lock.
- Old installed PWA versions need the new app shell once before they can check this flag. Closing/reopening while offline cannot guarantee a current notice.
- While active, work cannot be resumed through a new app entry until maintenance ends; saved drafts retain their existing expiry and restore policies.

Validation: node scripts/test-maintenance.cjs (Playwright dependency via browser-tests/node_modules).
Default state is OFF. No production environment setting or deployment was changed as part of local implementation.
