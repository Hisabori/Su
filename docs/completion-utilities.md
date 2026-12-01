# Completion utilities — 1.26.1

Completion panels in both appearance modes now expose weather and settings. Weather opens an independent scrollable screen and reuses existing opt-in region/location preferences. Closing weather/settings returns to the same confirmed completion; no work is restarted or resubmitted.

After checkout, weather and local settings stay available. Both the main history entry and settings history entry use the captured read-only completion history because checkout clears the login session. Community remains reachable as an action, but explains that signing in again is required after checkout; it never retains a logged-out credential or bypasses server authentication. Collector checkout blocking remains intact. Access-record retry is disabled after checkout.

Validation: targeted analysis passed and 14 focused completion/work-time tests passed. Browser fixture extends the existing single-submit workflow with weather/settings entry before and after checkout, plus signed-out community guidance.

Final verification: release/PWA build passed. Extended Chromium PWA regression passed completion and checkout weather/settings entry, signed-out community guidance, read-only history, offline shell, no page errors and exactly one work-result submission. Mock APIs only; no operational result writes. ZIP: artifacts/suho-angel-pwa-1.26.1.zip.
