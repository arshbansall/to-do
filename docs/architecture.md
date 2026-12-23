# Architecture

## Stack
- SwiftUI, macOS 14+, Swift 5.9. No third-party packages.
- Swift Package Manager builds it; `scripts/build-app.sh` wraps the binary into `ToDo.app`.
- SwiftData (SQLite) stores tasks at `~/Library/Application Support/ToDo/ToDo.store`. `TODO_STORE_PATH` overrides this for test runs.

## Layout
- `Sources/TodoCore`: model, day logic, Claude client, rewrite controller. No views.
- `Sources/ToDo`: the app and its views.
- `Tests/TodoCoreTests`: tests for TodoCore.

## Data
One model, `TodoItem`:
- Text: `originalText`, `title`, `details`, `question`, `answers`
- Undo: `previousTitle`, `previousDetails`
- Group: `quadrantRaw`, `suggestedQuadrantRaw`
- Dates: `createdAt`, `plannedFor`, `completedAt`, `rewrittenAt`

A task is active while `completedAt` is nil. It is in Today when `plannedFor` is set, and left over when that day is before today.

Enums are stored as raw integers and filtered in memory, because SwiftData predicates on enums are unreliable on macOS 14.

## Claude
- The app runs the installed Claude Code program (`claude -p`) with the user's own Claude login. No API key, and the app never reads the login.
- Model: `claude-haiku-5-5`. Output is constrained by a JSON schema.
- Each call has no tools, no MCP servers, no user settings and no saved session, and runs in an empty folder.
- The environment is reduced to HOME, USER and PATH, so a stray `ANTHROPIC_API_KEY` can't cause API billing.
- The note goes in on stdin. Calls stop after 60 seconds. Rewrite all runs three at a time.
- `Rewriter` is a protocol, so an API-key version can replace the CLI without touching the views.

- Usage counts against the Claude plan's normal limits.
- Anthropic's terms allow ordinary individual use of a plan login, but not offering it to other people through an app. Sharing this app means switching to an API key first.
- Anthropic plans to make `--bare` the default for `claude -p`, and that mode ignores the plan login. If rewrites start failing with a sign-in error after a Claude Code update, look there first.

## Privacy
Tasks stay on the Mac. Rewriting sends only that task's text and dates to Claude.

## Limits
- Not sandboxed, because it launches another program. It is for personal use, not the App Store.
- Signed locally only, so it is meant for the Mac it was built on.
