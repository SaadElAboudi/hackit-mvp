# Product workflows delivered — 5 December 2026

This delivery extends the reliability work with end-to-end account, meeting and execution workflows. It does not claim measured adoption or successful external-service validation.

## Accounts that preserve work

- Create an email/password account or log in from onboarding. Guests can upgrade from Profile; the server links their already-signed identity, preserving room membership.
- Login on another device restores the same identity and rooms. Signing into a different account does not merge unrelated identities.
- Passwords are bcrypt-hashed. A 192-bit recovery code is displayed once and only its digest is stored. The user must acknowledge saving the code before continuing.
- Recovery rotates the code and increments the session version, invalidating earlier account tokens. Old guest tokens are rejected once their identity is associated with an account, preventing a guest token from bypassing recovery.
- All-device logout revokes account sessions. WebSocket connections are closed locally on upgrade/recovery/logout, and client keepalives recheck session and membership, including across instances.
- Names persist to the account and room membership. Identity changes recreate the app's room-provider tree to discard the previous account's context.
- Email currently serves as an account identifier: email ownership is not verified. Recovery uses the saved code, not an email message. No SMTP provider, email reset or SSO is pretended available. Do not lose both password and recovery code.

## Meeting to document, decisions and tracked tasks

Open Overview → “Transformer une réunion en actions”.

1. Enter a title and paste notes/transcript. AI returns a structured draft; generation does not create executable tasks.
2. Review and edit the summary, decisions and actions. Remove incorrect suggestions or add missing items. Unrecognized owners are left unassigned; dates are not fabricated by fallback code.
3. Set a room-member owner and a deadline for every action. Save a draft and resume it later from the meeting list.
4. Publish explicitly. A transaction creates a validated versioned document, its room message, approved decisions and linked tasks. The decision sources point to the actual shared document.
5. The meeting, generated IDs and published status commit together. Simultaneous retries return the existing publication. A failed task write rolls back decisions, document, version, message and publication state.
6. Return to the shared document for discussion/export or to the execution board to follow progress.

Draft updates use a revision check. Only the draft's author or a room owner can modify/publish it. All room members can read the room's meeting history. MongoDB Atlas or another replica set capable of transactions is required. There is no partial-write fallback for standalone databases.

## Daily execution and useful deliverables

- Five document starters reuse the actual shared document engine: brief, executive synthesis, client update, handoff and team update. Each asks for factual context and opens the generated document in the shared channel; none sends an external email automatically.
- Opening an action from Overview or My Day now shows that specific action. Users can change status, priority, owner and deadline and persist progress notes.
- Priority and notes are parsed in the client model; action responses update the same provider used by live task events. A member must belong to the room before being assigned through the action API.
- Returning from chat preserves the selected room and its live task subscription, instead of clearing the application context when a route is popped.

## Verification and release gates

`backend/test/product.database.test.js` runs against an isolated, real MongoDB replica set via mongodb-memory-server. It validates account conversion, second-device login, recovery, old-token rejection, HTTP access after recovery, profile persistence, all-device logout, publication validation, concurrent retry idempotency, cross-room isolation, unauthorized publication and transaction rollback after an injected storage failure.

Flutter tests exercise recovery-code acknowledgement, rejected login, draft-only generation and persisted task notes. Full existing suites, static analysis, a JavaScript release build and the production dependency audit are run for delivery.

Still required before a public launch: validate Gemini output quality on real team notes, browser/device accessibility and interaction QA, genuine Slack/Notion exports, backup/restore and the coordinated staging rollout. The AI API is stubbed only in tests; production generation requires the configured server key and reports failure instead of returning a fake recap.

## AI request compatibility

The defaults now use `gemini-3.5-flash-lite` with `gemini-3.6-flash` as a supported text fallback; explicitly configured model names still take priority. Retired 1.x/2.0 and PaLM defaults were removed. Current-model requests omit deprecated sampling parameters and use the supported REST version. Provider safety settings remain at their defaults, and thought parts are not exposed as answer text. Streaming preserves UTF-8 across transport chunks and collects all public text parts.

Official references checked on 5 December 2026:

- [Gemini deprecation schedule](https://aistudio.google.com/docs/deprecations)
- [Gemini 3.5/3.6 migration parameters](https://aistudio.google.com/docs/whats-new-gemini-3.6)
- [Supported text-generation interface](https://aistudio.google.com/docs/text-generation?generate-content=true)

Before deployment, update old environment model pins as appropriate and verify generation with the actual server key. Contract tests use stubbed provider responses and do not claim a successful live-model request.

## Local verification result

- Backend lint: pass.
- Backend: **192 tests passed**, no skips, including five tests against a real isolated MongoDB replica set and current-model request/stream contracts.
- Flutter: **96 tests passed**, with eight pre-existing legacy suites skipped.
- Flutter analysis: no issues found.
- JavaScript web release build: pass. Wasm compatibility is still not claimed.
- Production npm dependency audit: zero known findings at verification time. The previously documented moderate development-tool findings are separate from this production result.
- No production database, account migration, live AI generation, or external connector destination was modified by these tests.
