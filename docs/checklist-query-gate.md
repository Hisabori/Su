# Checklist collector query gate

Before a confirmed work completion (including before starting), manual collector entry points show this in-app notification:

먼저 체크리스트 질문에 모두 답변해 주세요. 완료 후 수거기를 조회할 수 있어요.

The shared guard covers modern/legacy device views, history shortcuts and refresh. It runs before media changes, token reads or manual kiosk requests. It preserves answers, drafts, journal records and result idempotency. It uses the existing completion/server-completed status rather than hardcoding 19 questions. Existing background graph monitoring is unchanged. Completed and checked-out behavior keeps its prior rules. This is an in-app snackbar, not an OS Web Push subscription.

The default device sync browser fixture now verifies the new gate; older explicit diagnostic scenarios retain their historical behavior expectations. The main PWA fixture expects no manual device_check from a blocked active-work query.

Validation: analyzer passed with no issues; release web build and PWA preparation passed. Mock Chromium checklist gate test passed (no new kiosk request, result submit or deletion while blocked; same question retained; completed query available). Updated PWA workflow regression passed with no page errors and a single result submission. Build ZIP: artifacts/suho-angel-pwa-1.25.7.zip. This change has not been pushed or deployed.
