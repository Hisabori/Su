# Site maintenance notice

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
