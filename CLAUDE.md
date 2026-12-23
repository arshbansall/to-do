# To-do app

Personal Mac to-do app in SwiftUI. Read `docs/spec.md` (what), `docs/architecture.md` (how) and `docs/plan.md` (status) before changing anything.

## Commands
- Test: `swift test`
- Build the app: `./scripts/build-app.sh` (output: `build/ToDo.app`)
- Install: `./scripts/build-app.sh --install`
- Run with throwaway data: `TODO_STORE_PATH=/path/to/test.store build/ToDo.app/Contents/MacOS/ToDo`

## Rules
- Never test against the real store. Set `TODO_STORE_PATH`.
- Claude never changes a task unless the user clicked. Never lose `originalText`.
- Logic goes in `TodoCore` with a test; views stay thin.
- No third-party packages without asking.
- New stored properties need a default value, so existing data still opens.
- When behavior changes, update the spec in the same change. Tick tasks off in the plan.
