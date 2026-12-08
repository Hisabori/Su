# UI/UX optimization (local, 2026-12-08)

- Home shortcuts precede weather, so collector history, community and work history require less scrolling.
- Default Cupertino buttons use an explicit readable disabled foreground; disabled actions remain blocked.
- Remaining questions use a natural count and never show a negative value.
- Legacy appearance and work/session/submission policies are unchanged.

Checks: build/ux-optimization-tests.log, build/ux-optimization-analyze.log, build/ux-optimization-build.log.
This is a revision of 1.31.0. Production release authorized on 2026-12-09; deployment readiness is verified separately.

Verified: 10 focused Flutter tests passed; full analyze passed; release web build and PWA preparation passed; mocked-API browser regression passed with zero browser errors and one result submission. Reviewed home portrait screenshot. Browser back-navigation test now waits for bus route removal before leaving weather, avoiding a transition race. Real iPhone Safari remains unverified.
Artifact: artifacts/suho-angel-pwa-1.31.0-ux.zip.

