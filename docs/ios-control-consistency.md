# iOS control consistency — 1.26.0

The modern theme now explicitly uses TargetPlatform.iOS, Cupertino page transitions on every host platform, iOS-sized text/elevated buttons and filled borderless resting input fields. Adaptive switches/selection therefore follow the modern iOS presentation even on an Android/Windows browser. Legacy theme configuration remains separate.

Modern weather settings use a Cupertino action sheet with a cancel action and scrollable city actions instead of a Material dropdown. Existing region selection, key entry, location consent and weather-off behavior are reused. This is Flutter iOS-inspired UI, not native OS permissions or Apple certification. Glass refinements and weather status feedback from local 1.25.9 are included. Workflows and API payloads are unchanged.

Verification: targeted analysis passed after correcting a transition-map const declaration; 18 focused tests passed, including iOS sheet/cancel without an API request, weather preferences, completion accessibility and glass route preservation.

Final verification: release web build and PWA preparation passed; Cupertino icon font is now bundled through pinned cupertino_icons 1.0.8 (only one new dependency). Mock weather browser flow passed 11 scenarios and main PWA regression passed 8 scenarios, with zero page errors and one result submission. Weather action-sheet screenshot reviewed at build/ios-unify-screens/ios-weather-options.png. The browser semantics issue found during migration was resolved by using an explicitly labeled common icon button to open the iOS action sheet. No live deployment was performed. ZIP: artifacts/suho-angel-pwa-1.26.0.zip.
