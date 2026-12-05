# Hackit MVP

[![Monorepo CI](https://github.com/SaadElAboudi/hackit-mvp/actions/workflows/monorepo-ci.yml/badge.svg)](https://github.com/SaadElAboudi/hackit-mvp/actions/workflows/monorepo-ci.yml)
[![Backend REAL CI](https://github.com/SaadElAboudi/hackit-mvp/actions/workflows/backend-real-ci.yml/badge.svg)](https://github.com/SaadElAboudi/hackit-mvp/actions/workflows/backend-real-ci.yml)
[![Coverage Status](https://codecov.io/gh/SaadElAboudi/hackit-mvp/branch/main/graph/badge.svg)](https://codecov.io/gh/SaadElAboudi/hackit-mvp)

Hackit is a collaborative AI workspace where a channel ("Salon") is the core unit: team members chat in real time, trigger AI actions with mentions and slash commands, and produce shared outputs (documents, decisions, briefs, research cards, and missions).

Current product direction is documented here:
- `codex.md` (product specification and completed roadmap phases)
- `docs/architecture.md` (system architecture and module boundaries)
- `docs/implementation_roadmap.md` (next implementation phases with concrete deliverables)

## Reliability review (December 2026)

The repository now includes signed device sessions, expiring private-room invitations,
WebSocket membership checks, scoped task mutations, durable snooze preferences,
room-switch race protection, an actionable overview, and a source-based web build.

Read `docs/industrialization_review_2026-12-04.md` for verified checks, limitations,
and the required migration of previously unsigned identities. Do not deploy this
identity change over existing users without planning the ownership migration.

## Product workflows (December 2026)

- Recoverable accounts preserve guest room membership and support login across devices.
- Meeting notes become a reviewed draft, then a shared versioned document and linked decisions/tasks through an atomic publication.
- A deliverable library and task-detail screen connect daily work to actual shared outputs and tracked follow-up.

Usage, security contracts and release limits: `docs/product_workflows_2026-12-05.md`.

## What Is Working Today

- Real-time collaborative channels (`Salons`) with WebSocket updates.
- Shared AI orchestration via `@ia` and slash commands.
- Commands implemented in production paths:
  - `/doc` to create shared artifacts.
  - `/search` to attach research outputs.
  - `/decide` to extract decisions and next steps.
  - `/brief` for pre-meeting summaries (manual and proactive suggestions).
  - `/mission` for specialized mission agents.
  - `/share slack|notion` for external sharing.
- Room-scoped integrations:
  - Slack connect/disconnect/status/share.
  - Notion connect/disconnect/status/export.
- Mission specialization profiles (`auto`, `strategist`, `researcher`, `facilitator`, `analyst`, `writer`).
- Backend and integration tests covering orchestrator, WebSocket flows, and sharing integrations.

## Tech Stack

- Frontend: Flutter (web and desktop targets in this repo).
- Backend: Node.js (Express-style API + WebSocket room hub).
- Database: MongoDB Atlas models for rooms, messages, artifacts, missions, memory.
- AI: Gemini-based orchestration with resilient fallbacks.
- Deployment:
  - Backend on Render (see `render.yaml`).
  - Static web build via `frontend_flutter/gh-pages`.

## Repository Structure

```text
hackit-mvp/
  backend/            # Node API, orchestrator, models, tests
  frontend_flutter/   # Flutter app (channels UI, providers, services)
  shared/             # Shared config/types
  docs/               # Architecture, roadmap, strategy, guides
  codex.md            # Product spec + phase tracking
```

## Local Setup

### Backend

```bash
cd backend
npm ci
cp .env.example .env
# Set MONGODB_URI, GEMINI_API_KEY and a stable SESSION_SECRET in .env.
npm run dev
```

### Frontend (Flutter web)

```bash
cd frontend_flutter
flutter pub get
flutter run -d chrome --web-port 8080 --dart-define=API_BASE_URL=http://localhost:3000
```

Secrets and environment setup:
- `docs/secrets.md`

## Test Commands

```bash
# backend
cd backend && npm test

# backend coverage
cd backend && npm run test:coverage

# flutter analyze and tests
cd frontend_flutter && flutter analyze
cd frontend_flutter && flutter test -r compact
```

## Full local validation

Use Node 22.16.0 and Flutter 3.35.7. `npm run quality:local:strict` runs backend
lint/tests and the complete active Flutter suite with blocking analysis.

```bash
API_BASE_URL=https://your-backend.example npm run build:web
```

`/health` is liveness; `/ready` verifies database connectivity and AI configuration.
External API correctness and real multi-user workflows still require staging QA.

## Deployment Notes

- Render blueprint and guide:
  - `render.yaml`
  - `docs/render_deploy.md`
- GitHub Pages static frontend (if enabled in repository settings):
  - `https://saadelaboudi.github.io/hackit-mvp/`

## Contributing

- Keep commits focused and explicit.
- Add or update tests for backend behavior changes.
- Update docs when product behavior or API contracts change.

## License

MIT (see repository license information).