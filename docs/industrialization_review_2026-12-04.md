# Reliability and usability review — 4 December 2026

Follow-up delivery: `docs/product_workflows_2026-12-05.md` adds recoverable accounts, meeting publication and execution workflows. The limitations below describe this original review snapshot; use the follow-up for current feature contracts.

This review fixes concrete defects found in the repository. It does not certify a production deployment or claim product-market fit.

## Corrected

- REST identity was a freely chosen `x-user-id`; production now requires server-signed device sessions. The browser stores a bearer credential and renews it before expiry. These are device sessions, not recoverable user accounts or enterprise SSO.
- Private room join accepted a bare room id. Invitations now carry a room-bound, seven-day signed credential.
- WebSocket membership and identity were unchecked. Signed session and persisted room membership are now checked before subscription; malformed JSON shapes are rejected, payload size is bounded, dead peers are terminated, and legacy thread subscriptions are disabled outside the test compatibility mode.
- Room responses included Slack/Notion credentials. Both list and individual response serialization remove them.
- Task actions selected a task by id without a room filter. Every mutation now filters by room and validates its update.
- Changing priority acknowledged success but did not store priority. It now persists a typed field and affects ranking. Notes use atomic append instead of replacing the description.
- Task updates were sent as malformed chat messages. They now use a dedicated event and update the live task list.
- Parallel room loads returned too early, and an unavailable backend could trigger default-room creation. Loads now share one in-flight result; failed fetches cannot create replacement rooms.
- Late room responses could subscribe to the wrong room and contaminate another room's state. Generation guards, complete context reset, socket teardown and cancellation protect switching.
- Room history loaded the first 150 messages instead of the latest 150. It now fetches newest messages and restores chronological display. Reconnection resyncs messages, tasks and decisions; removing a member disconnects their live sockets.
- Own messages from another tab were ignored. HTTP and WebSocket confirmations now deduplicate by message id.
- Reminder and inbox snoozes now persist in MongoDB with room/user isolation and automatic expiry. The previous inbox snooze map was never read by the listing endpoint.
- Inbox filter changes could display an older response. Generation guards discard obsolete requests.
- My Day's reminder and context controls showed success messages without doing the action. Reminder sends a real room message; context opens the execution board.
- The overview now presents actual open tasks, blockers, overdue work and clear next actions. Errors have retry controls. Desktop uses a navigation rail; small screens retain bottom navigation.
- CI now runs the complete active Flutter suite, blocking analysis and a release web build; backend install failures are no longer hidden with npm install fallback.
- Render builds Flutter from source with an explicit API URL, instead of copying a potentially outdated committed bundle and rewriting minified JavaScript.
- `/health` is liveness; `/ready` is readiness and returns 503 without database or AI configuration.

## Production migration: required before deployment

1. Back up MongoDB and retain the current deployment for rollback.
2. Set a stable random `SESSION_SECRET` (minimum 32 characters). Render blueprint generates it on initial provisioning; existing services need their environment updated. Preserve it across releases. Rotating it invalidates existing sessions and invitations.
3. Set `MONGODB_URI`, `GEMINI_API_KEY`, `FRONTEND_ORIGIN`, `APP_BASE_URL`, and frontend `API_BASE_URL` to the actual environments. Check `/ready` after deployment.
4. Previous unsigned device ids cannot be safely claimed: accepting a claimed old id would restore impersonation. Existing rooms need an operator-assisted ownership transfer or fresh invitations after confirming ownership. Use `node backend/scripts/transferRoomIdentity.js --room OBJECT_ID --from VERIFIED_OLD_ID --to SERVER_ISSUED_ID` from the repository root for a dry run, then add `--apply` only after verifying the person. Run from `backend/` if the database URI is in its `.env`. Historical authorship and task ownership are preserved; reassign active work explicitly. Do not silently auto-migrate them.
5. Previous unsigned invitation links no longer grant private-room membership. Generate fresh invitations.
6. Rotate Slack/Notion credentials that may have been exposed by the previous API response contract.
7. Complete the real two-user staging scenario: invitation, conversation, AI document, revision, decision/tasks, task status sync, reconnect, Notion export and error recovery. Use a disposable room and real isolated connector destinations.

## Remaining limits

- Recoverable accounts, verified email/SSO, session revocation and administration are still required for a commercial multi-device identity system. Device-token expiry currently requires operator-assisted recovery if renewal did not occur in time.
- No real MongoDB/AI/Slack/Notion environment was used in this review's automated tests. Model and connector stubs do not prove external availability, database transactions or scale.
- Instrumentation and some operational aggregates still use process memory. Multi-instance correctness and restart persistence require a durable store and integration tests.
- Full browser interaction, keyboard/screen-reader review, penetration testing, load testing, backup restore and production monitoring sign-off remain deployment gates.
- Historical skipped Flutter suites remain skipped; a green active suite is not coverage of archived features.
- Meeting Copilot, advanced escalation, ROI evidence and additional connectors are product work, not claimed delivered here.

## Verification evidence

Local runtime: Node 22.16.0 ARM64, Flutter 3.35.7 / Dart 3.9.2.

- Backend ESLint: passed with zero warnings.
- Backend full test suite: 185 passed, zero failures or skips.
- Flutter static analysis: no issues found.
- Flutter full active test suite: 92 passed; 8 pre-existing legacy suites skipped.
- Responsive overview tests at 390px and 1280px: passed, including primary action and error state.
- New tests cover signed identity tampering, private invitations, credential redaction, socket membership denial, scoped task mutations, persisted snooze queries, readiness/JSON correlation, concurrent room loading and stale room responses.
- Web release build from source: JavaScript target. Wasm compatibility warnings remain in dependencies; Wasm is not claimed supported.
- Browser, live database and third-party integrations: not validated in this run.

Deploy the matching frontend and backend together. Old committed root/`gh-pages` bundles are not regenerated by this change; they must not be used with the new signed-session backend. The CI web artifact and Render source-build path are the supported outputs for this revision. No production deployment or database migration was performed by this review.

## Dependency audit follow-up

Production audit initially reported 20 affected package entries, including 3 critical. Compatible dependency updates, removal of the unused Google OAuth SDK, and a same-major minimatch override for the legacy scraper remove all known production findings. The development server was updated from nodemon 2 to 3, removing the remaining high-severity development findings. Nine moderate findings remain in development tooling; these are not included in the zero-production-finding claim. Production auditing is now a blocking CI step. Backend lint and all 185 tests pass after the dependency refresh.
