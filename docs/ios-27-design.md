# iOS 27-inspired PWA design — 1.31.0

This is a Flutter Web interpretation of Apple's design guidance, not native UIKit Liquid Glass.

- Default appearance: stable, uniform content cards, restrained shadows, translucent navigation and capsule buttons.
- Home: work readiness, checklist count and duration badges; clearer section hierarchy.
- Questions: grouped progress and remaining question count.
- Completion: start/end time tiles, stacked on narrow layouts or with large text. Missing server times stay explicitly unconfirmed.
- High contrast: opaque navigation and stronger card borders. No claim of synchronizing iOS system glass appearance settings.
- Legacy appearance and all work submission, device check, passkey and checkout policies are preserved.

References:
https://www.apple.com/os/ios/
https://developer.apple.com/design/human-interface-guidelines/materials

Validation logs: build/design-final-tests.log, build/design-final-analyze.log, build/design-final-build.log, build/design-refinement-browser.log.
Real iPhone Safari and VoiceOver remain unverified. No production deployment is part of this design change.

Verified locally (2026-12-08):
- flutter analyze --no-pub: no issues.
- Final focused Cupertino/home/question/completion tests: 14 passed.
- Earlier convenience/slide checkout regression set: 18 passed before final surface styling.
- Release JavaScript web build and prepare-pwa.py: passed.
- test-pwa.cjs: passed with mocked original APIs, zero browser errors, one work-result submission.
- Reviewed portrait home and completion screenshots; real iPhone rendering remains unverified.
- Artifact: artifacts/suho-angel-pwa-1.31.0.zip (build/web contents only; no env files).
