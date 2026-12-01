# Daily convenience and overview — 1.27.0

- Modern home displays the actual assigned step count and the user-confirmed named-shift display schedule/duration. This does not change automatic scheduling or submitted timestamps.
- Weather offers explicit quick city selection without requiring geolocation, and an observed feels-like difference (when available) and an explicit unavailable message when apparent temperature is not supplied. It does not fabricate an apparent temperature or forecast.
- Local history supports work name/date/result-ID search and saved/unconfirmed status filters with a visible count. Date visibility rules remain: unconfirmed records are shown outside today's date unless the user deliberately filters them. Signed-out history stays read-only; filtering never submits a record.
- Community adds compact/detailed preview mode for already-loaded posts, independent of API data and moderation permissions. Search remains explicitly limited to loaded posts.

No server API, authentication, work-result journal, duplicate guard or legacy preference storage was changed. Targeted analysis and 26 focused Flutter tests passed. Browser validation and build results follow separately.

Signed-out community guidance now uses a Cupertino confirmation dialog so the authentication requirement remains visible until acknowledged. It does not transmit a request or change the completed work state.

Final verification: targeted analysis passed; 26 focused Flutter tests passed (the 3 new convenience tests also passed again after wording refinement). Release JavaScript/PWA build passed. Mock Chromium weather scenarios (11), main PWA workflow including completion/checkout, and community create/edit/search/comment/moderation flow plus compact-view switching passed. No page errors in the PWA flow; exactly one work-result submission. All server writes in browser verification were mocked, not operational. ZIP: artifacts/suho-angel-pwa-1.27.0.zip. Not pushed/deployed.
