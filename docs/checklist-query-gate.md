# Checklist collector query gate

Before a confirmed work completion (including before starting), manual collector entry points show this in-app notification:

먼저 체크리스트 질문에 모두 답변해 주세요. 완료 후 수거기를 조회할 수 있어요.

The shared guard covers modern/legacy device views, history shortcuts and refresh. It runs before media changes, token reads or manual kiosk requests. It preserves answers, drafts, journal records and result idempotency. It uses the existing completion/server-completed status rather than hardcoding 19 questions. Existing background graph monitoring is unchanged. Completed and checked-out behavior keeps its prior rules. This is an in-app snackbar, not an OS Web Push subscription.

The default device sync browser fixture now verifies the new gate; older explicit diagnostic scenarios retain their historical behavior expectations. The main PWA fixture expects no manual device_check from a blocked active-work query.

Validation: analyzer passed with no issues; release web build and PWA preparation passed. Mock Chromium checklist gate test passed (no new kiosk request, result submit or deletion while blocked; same question retained; completed query available). Updated PWA workflow regression passed with no page errors and a single result submission. Build ZIP: artifacts/suho-angel-pwa-1.25.7.zip. This change has not been pushed or deployed.

## Centered glass guidance (1.25.8)
The checklist query notice now uses an app-owned modal labeled 수호천사 안내, with a frosted rounded surface, dimmed backdrop and a 52px confirmation button. It does not imitate browser permission text or request notification/location permissions. High contrast uses an opaque surface; content scrolls on small screens/large text. A state guard prevents duplicate dialogs. Confirm/dismiss does not advance questions or issue kiosk/result writes. Narrow 320x568 with 2x text and high contrast dismissal widget test passed.
Validation for 1.25.8: analyzer and release/PWA build passed; narrow large-text/high-contrast widget test passed; mocked Chromium modal confirmation -> same question -> work completion -> collector query test passed. Preview: build/glass-notice-preview.png. No production records or permissions were changed. ZIP: artifacts/suho-angel-pwa-1.25.8.zip. Not deployed.
