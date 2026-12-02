# Unassigned collector diagnosis — 2026-12-02

Read-only observation in the logged-in original administrator UI: worker 정재규 / cesco22 exists and is enabled. In the 오전근무 assigned-worker table, the same account's 관리기기 displayed 미지정. Other workers in the same table had named kiosks. The list ordinal was not treated as a server UID. No account, work, device assignment or result was changed.

Code finding: WorkScreen.fetchDeviceReading returned null without an explanation when the stored login partner/kiosk assignment was empty. The manual query then ended with no values. The local change rejects that missing assignment explicitly and displays an actionable administrator-assignment/re-login message; missing data is never converted to 0%, and no substitute kiosk is selected. Manual query failures preserve the existing API failure explanation.

The administrator setting is the observed issue; the affected worker's own login response/network request has not been captured, so the exact cached state on that device remains unverified. The user must identify the intended kiosk before changing this worker's assignment. A fresh login is required after server-side assignment changes because login metadata is cached.

Local verification: targeted analysis, release/PWA build and mocked missing-assignment browser test passed. An unassigned worker receives the explicit guidance with zero kiosk requests, no 0% substitution, no delete and no extra result write. Version 1.27.1 is local only; actual server assignment remains unchanged pending the intended kiosk name.
