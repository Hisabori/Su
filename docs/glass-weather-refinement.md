# Glass and weather refinement — 1.25.9

Modern iOS surfaces now use the shared clipped frosted panel with stronger static reflection rims and cool neutral tinting. Blur is bounded to each card (16px); no extra animation controller was added. High contrast retains an opaque surface. Legacy mode, Navigator structure and workflow storage keys remain intact.

Weather includes explicit fresh/stale/failed-refresh status. Stale observations hide decorative sky effects and stop animation. Rain/snow particle count is bounded (18–48), scaled by the supplied precipitation; wind changes particle drift and rain slant. These are decorative visual mappings, not extra weather measurements or a forecast. Existing reduced-motion/high-contrast, background/covered-route suspension, opt-in location and separate weather authentication remain unchanged.

Verification: 10 focused Flutter tests passed, including stale-data presentation/effects and screen-state preservation. Targeted Dart analysis passed. No production deployment or API configuration change was performed.

Release/PWA build passed. Mocked Chromium weather flow passed 11 scenarios (opt-in/geolocation, rain/snow/night, failed refresh retaining data, region restore, effects preferences, dark/reduced motion, landscape, off, masked transient key and reload removal), with zero production writes. Rain, dark night and landscape screenshots reviewed under build/glass-weather-screens. Targeted analysis passed; focused tests passed 10/10. ZIP: artifacts/suho-angel-pwa-1.25.9.zip. Live deployment not performed.
