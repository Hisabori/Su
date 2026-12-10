# Administrator login diagnosis — 2026-12-10

Current read-only Vercel metadata confirms that the existing private `suho-community` store remains `limits-exceeded-suspended`, with `billingState: suspended` and `usageQuotaExceeded: true`. The project latest production deployment is READY (`dpl_BAoZgNRxKvzMYrFoTKSaPus9zVbM`). No exact quota reset date or exceeded usage metric was established.

The login implementation preserved a successful upstream work login when session persistence failed, but omitted the community session and administrator flag. The administrator page treated that response as an account/password failure. This is a confirmed misleading error path; the screenshot alone cannot establish whether this particular password was accepted. No real credentials were used.

Local changes add `community_session_error_code: SESSION_STORAGE_UNAVAILABLE` after an authenticated upstream login whose session cannot be stored. The administrator page distinguishes this dependency failure from rejected credentials and missing management authorization. Failure still denies access to the management dashboard; no authentication fallback was introduced. Work login behavior is preserved.

Validation: all 53 Node tests passed. The mocked Chrome administrator flow passed storage failure, rejected credentials, successful login, maintenance controls, access listing, moderation, text rendering and memory-only credentials. Production login was not tested and these changes have not been deployed. Public source fetch from the execution environment failed.

Recovering actual administrator access still requires recovery of the existing store. No billing settings, plan, storage connection, maintenance state or production records were changed. Replacing the store would not recover its existing records.
