# IronLog

Personal iOS strength-training log. Specs are in `docs/specs/`; progress and milestones are in `docs/roadmap.md`.

## How we work

Claude implements; the user oversees at a high level and reviews at the checkpoints in `docs/roadmap.md`.

- Decide details without asking. Stop for changes to scope, the saved data format or cost.
- Up to 4 agents at once, each in its own git worktree and branch, editing only the modules in its brief.
- Package manifests, `project.yml` and `Domain` contracts are changed only by the coordinating session. An agent that needs a contract change reports it.
- The coordinator reviews agent work, runs `scripts/test.sh`, then merges to `main`.
- Never push without being asked.

## Commands

- Core tests: `swift test --package-path Packages/IronLogCore`
- Everything: `scripts/test.sh`
- Main flows in the real app, before each checkpoint: `scripts/ui-test.sh`
- After editing `project.yml`, or adding or removing files in `App/`: `xcodegen generate`

## Conventions

- Swift 6 language mode, iOS 26 minimum, no third-party runtime dependencies.
- `Domain` imports only Foundation. Feature modules never import each other.
- SwiftData types stay inside `Persistence`; other modules use value types and repository protocols.
- Inject time (`now: () -> Date`); do not call `Date()` in logic.
- Every package target and shared contract is declared up front in the foundation step, so agents never need to edit manifests.
- `IronLog.xcodeproj` is generated. Never edit or commit it.
- Signing values go in `Config/Local.xcconfig`, which is not committed.
