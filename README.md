# Stride

[![CI](https://github.com/qobulovasror/Stride/actions/workflows/ci.yml/badge.svg)](https://github.com/qobulovasror/Stride/actions/workflows/ci.yml)
![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B)
![Node.js](https://img.shields.io/badge/Node.js-22%2B-339933)

**English** · [O'zbekcha](README.uz.md)

A goal planner for Android that turns a long-term plan into today's next action. AI can suggest changes to the plan, but nothing changes until you accept it.

<p>
  <img src="docs/screenshots/05-today.png" width="24%" alt="Today: the next action with its time and a start button">
  <img src="docs/screenshots/03-import-review.png" width="24%" alt="Reviewing actions extracted from an imported plan">
  <img src="docs/screenshots/08-session.png" width="24%" alt="Recording a session: difficulty, note, done or partly done">
  <img src="docs/screenshots/10-results.png" width="24%" alt="Results: coverage, statuses and weekly bars">
</p>

The app's interface is in Uzbek.

> **Status:** internal version for review, not production-ready. The AI flows are tested with a mock provider, not yet end to end with a real one. See the [review notes](docs/review-handoff.md).

## Features

- **Import a plan** from text, Markdown or JSON. Each action keeps the source passage it came from, and text that is not a task is kept as a knowledge card.
- **How, why and source** for each action, one tap away.
- **Honest records.** Planned and actual amounts are stored separately, and a session can be done, partly done or skipped.
- **Offline first.** Records are saved on the phone and sent when the network returns, without duplicates.
- **Versioned plans.** Every change creates a new version, and past records stay tied to the plan of their time.
- **Reminders** with quiet hours, snooze and a configurable lead time.
- **Works without AI.** Planning, sessions and statistics need no AI key.
- **Private by default.** Health and spiritual data are not shared with AI until you allow it. You can export or delete everything.

## Architecture

```mermaid
flowchart LR
    M["Android app<br/>Flutter, SQLite"] -- REST --> API
    X[External AI assistant] -- MCP --> MCP
    subgraph Server["TypeScript server"]
        API["REST API"] --> D
        MCP["MCP server, OAuth 2.1"] --> D
        AI["Built-in AI chat and import"] --> D
        D["Domain rules<br/>proposals, versions, statistics"]
    end
    D --> PG[(PostgreSQL)]
    AI -.-> L["Anthropic or mock"]
```

The app, the built-in AI and external assistants all change a plan the same way: they create a **proposal**, the server checks it against the current version, and accepting it writes a new version. Statistics are calculated by code, never by the model.

| Part | Stack |
|---|---|
| Mobile | Flutter, SQLite, Android Keystore |
| Server | TypeScript, Fastify, Zod, PostgreSQL 18 |
| AI | Anthropic SDK, Model Context Protocol |

## Quick start

You need Node.js 22 or newer, Docker and Flutter 3.41 with the Android SDK.

**1. Database**

```bash
git clone https://github.com/qobulovasror/Stride.git
cd Stride
docker run -d --name stride-postgres \
  -e POSTGRES_USER=stride -e POSTGRES_PASSWORD=stride -e POSTGRES_DB=stride \
  -p 55432:5432 postgres:18-alpine
```

**2. Server**

```bash
cd server
cp .env.example .env
npm install
npm run migrate
npm start            # http://localhost:8787
```

**3. App**, in a second terminal

```bash
cd mobile
flutter pub get
flutter run --dart-define=STRIDE_API=http://10.0.2.2:8787
```

`10.0.2.2` is the computer as seen from the Android emulator. On a real phone, use the computer's local IP address.

### Turning on AI

Set these in `server/.env`:

| Mode | Settings |
|---|---|
| Real provider | `AI_PROVIDER=anthropic`, `ANTHROPIC_API_KEY`, `AI_MODEL` |
| Offline demo | `AI_PROVIDER=mock`, `DEMO_MODE=true` |

In demo mode, `npm run seed:demo` creates a sample account and plan. The mock provider follows fixed rules, so its answers say nothing about real AI quality.

## Connecting an AI assistant

The server speaks MCP over Streamable HTTP at `/mcp`. Clients register and sign in with OAuth 2.1 and PKCE, and you can revoke access in the app.

| Tool | Purpose |
|---|---|
| `get_plan` | Read the current plan |
| `get_progress_summary` | Read calculated progress |
| `get_action_sources` | See where an action came from |
| `propose_plan_import` | Propose a new plan |
| `propose_plan_patch` | Propose changes to the plan |

The assistant can only propose. You accept or reject in the app.

## Tests

```bash
docker exec stride-postgres createdb -U stride stride_test   # once

cd server && npm run typecheck && npm test   # 226 tests
cd ../mobile && flutter analyze && flutter test # 92 tests
```

CI runs both on every push.

## Project structure

```
server/src/
├── domain/   plan rules, proposals, scheduling, statistics
├── api/      REST and OAuth routes
├── mcp/      MCP server
├── ai/       provider interface, chat, import
└── db/       repositories and migrations runner
mobile/lib/   Flutter app
samples/      sample plans (CC0)
docs/         architecture, decisions, screenshots
```

## Documentation

In Uzbek: [architecture](docs/architecture.md), [operations](docs/operations.md), [platform decisions](docs/platform-decisions.md), [backlog](docs/backlog.md), [privacy policy](docs/privacy-policy.md). Production settings and release builds are described in the [Uzbek README](README.uz.md).

## License

[MIT](LICENSE). The sample plans in `samples/` are CC0.
