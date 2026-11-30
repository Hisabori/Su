# Completion hours recovery — 2026-11-30

## Observed cause
The logged-in worker completion screen showed missing hours. A read-only retry returned HTTP 200 / ret 7 from work_info. The work had an empty auto_start_time and no end_time. std_work_minutes / std_rest_minutes describe a cycle and cannot establish a shift duration. This was not an observed CORS failure.

## Change
Prefer the receipt's original server schedule. When incomplete, a confirmed receipt can read its own date from list_work_result. Require the same user, work, process version and date. Prefer the original result ID; if kiosk synchronization replaced it, require a unique match of both submitted timestamps. Display actual_start_time / actual_end_time as "서버 저장 근무시간", separately from the app's answer times. Cache verified display metadata locally without changing the receipt request or original result ID.

Recovery does not submit, delete or update server results. Missing, ambiguous, foreign or invalid records remain explicitly unconfirmed. An absent schedule is not replaced by a hardcoded duration. Both completion styles and local history use the same verified display times.

## Verification
Flutter analyze: no issues. All 145 Flutter tests passed, including six stored-hours service/model tests and a distinct-source widget test. Browser fixture and production observations are recorded separately after execution; mock responses are not proof of production storage.

Release 1.25.4+48 JavaScript/PWA build passed. New Chromium fixture passed stored-hours recovery, replaced result ID matching, reload persistence and history display with exactly one result submission and one read. Existing PWA workflow (8 scenarios) and status reentry fixture passed. These are mocked API tests; production reads are separate.

## Production verification
2026-11-30 (Asia/Seoul): pushed f01947f to main with explicit release approval. Vercel deployment dpl_AFt4pPcKBxGKgJnabZpuRAYi5Xue reached READY; the public version endpoint reported 1.25.4 / 48. Reloaded the existing logged-in worker completion screen through the browser UI. It displayed "서버 저장 근무시간" with 오전 9:33 → 오전 9:41, replacing the missing-hours message. This verifies the deployed read-only display recovery for that existing receipt. No work-start, work-completion, checkout or kiosk-query action was executed during verification, and no operational result was created or edited by this check. Other users' actual receipts were not independently checked.

## User-confirmed display schedule (1.25.5)
The user specified 오전근무 09:00–12:00 and corrected 오후근무 to 12:15–15:30. Completion and history use these display hours for those exact shift names (ignoring whitespace), anchored to the receipt work date. Other work names retain the verified server schedule/stored-hours behavior. The label is "정해진 근무시간", not a claim that the original API supplied this configuration. No API payload timestamps, automatic scheduling, device checks or submission rules changed. Focused Flutter tests: 20 passed, including both shift durations and preservation of actual response timestamps.
