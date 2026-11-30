# Completion hours recovery — 2026-11-30

## Observed cause
The logged-in worker completion screen showed missing hours. A read-only retry returned HTTP 200 / ret 7 from work_info. The work had an empty auto_start_time and no end_time. std_work_minutes / std_rest_minutes describe a cycle and cannot establish a shift duration. This was not an observed CORS failure.

## Change
Prefer the receipt's original server schedule. When incomplete, a confirmed receipt can read its own date from list_work_result. Require the same user, work, process version and date. Prefer the original result ID; if kiosk synchronization replaced it, require a unique match of both submitted timestamps. Display actual_start_time / actual_end_time as "서버 저장 근무시간", separately from the app's answer times. Cache verified display metadata locally without changing the receipt request or original result ID.

Recovery does not submit, delete or update server results. Missing, ambiguous, foreign or invalid records remain explicitly unconfirmed. An absent schedule is not replaced by a hardcoded duration. Both completion styles and local history use the same verified display times.

## Verification
Flutter analyze: no issues. All 145 Flutter tests passed, including six stored-hours service/model tests and a distinct-source widget test. Browser fixture and production observations are recorded separately after execution; mock responses are not proof of production storage.

Release 1.25.4+48 JavaScript/PWA build passed. New Chromium fixture passed stored-hours recovery, replaced result ID matching, reload persistence and history display with exactly one result submission and one read. Existing PWA workflow (8 scenarios) and status reentry fixture passed. These are mocked API tests; production reads are separate.
