# Lottie UI feedback

The Flutter `lottie` player is pinned to 3.8.2. Only its required new transitive packages (archive and posix) were added; existing locked versions were retained. See https://pub.dev/packages/lottie/versions/3.8.2 for the player documentation and MIT license.

Two original vector animations are bundled locally under assets/animations. No remote LottieFiles artwork, account, API key or runtime download is required. The modern iOS completion mark and loading skeleton status use finite 1.2-second, 30-fps decorative feedback. Actions never wait for animation completion. Reduced motion, accessible navigation, background app lifecycle and legacy appearance use static icons. Animation loading errors also use a static fallback. Screen reader status text remains on the original parent; animation is decorative.

This local release also includes the user-confirmed display schedule: morning 09:00–12:00, afternoon 12:15–15:30. Actual API submission timestamps remain unchanged.

Validation: Flutter analyze passed. Full Flutter suite: 146 passed; additional animation asset parsing/reduced-motion tests: 2 passed. JavaScript release build and PWA preparation passed. Chromium mocked PWA workflow: 8 scenarios passed, no page errors, one result submission. Completion screenshot visually reviewed. Production deployment has not been performed for 1.25.6.
