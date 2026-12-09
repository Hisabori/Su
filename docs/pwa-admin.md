# PWA administration

Entry: `/pwa-admin.html` (also linked from the maintenance notice). In the worker PWA, a newly authenticated cesco31 session exposes Settings → PWA 관리페이지. The management page requires its own login and stores credentials only in memory; reloading requires login again.

Permissions: the server marks a community session as `pwaAdmin` only after a successful original-server login using the exact account `cesco31`. UID 31 and username suffixes are not inferred as identities. Every management request verifies the stored session, bearer binding, expiry and original-server token validation. Client flags and submitted user IDs cannot grant access. Existing community-admin permissions outside this page remain unchanged.

Features:
- Read current maintenance state and switch it on/off with confirmation.
- Read paginated access records (no deletion/export).
- Read community posts, hide/unhide, pin/unpin notices, read/resolve reports with confirmation.
- No original work-result creation, update or deletion.

The private Blob setting `pwa/settings/maintenance.json` takes precedence over `SITE_MAINTENANCE`. Without a stored override the existing environment flag applies. The public status endpoint exposes only `active`. Admin changes need no deployment. If Blob storage is unavailable, changes fail visibly; they are never reported as saved.

Current implementation is local, not deployed. Existing live maintenance remains unchanged. Backend checks use fake upstream responses and in-memory Blob storage; browser management checks use mocked APIs. Real admin credentials and production mutations were not exercised.

Validation:
- node --test test-js/pwa-admin.test.cjs test-js/community.test.cjs
- node scripts/test-pwa-admin.cjs
- node scripts/test-maintenance.cjs
- build/pwa-admin-analyze.log, build/pwa-admin-build.log

Results: 12 community/admin server tests and 11 collector regression tests passed. Mocked admin browser and maintenance browser checks passed. Flutter analyze reported no issues; release web build and PWA preparation passed. Worker PWA mocked-API browser regression passed with zero browser errors and one result submission.
The static web artifact is artifacts/suho-angel-pwa-admin-local.zip; its API/server code is in the repository and requires the existing backend hosting and private Blob configuration.
