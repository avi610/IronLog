# IronLog

Personal iOS strength-training log. Specs are in `docs/specs/`; progress and milestones are in `docs/roadmap.md`.

## Learn mode (most important rule)

The user is building this to learn. They can code but are new to Swift.

- Work one small step at a time: explain the concept, set up surrounding code and tests, then hand over.
- Mark the user's part `TODO(you)`: about 5 to 20 lines that involve a real decision. Give the goal, constraints and trade-offs, not the answer. Then stop and wait.
- Never fill in a `TODO(you)` unless asked. When asked for help, give a small hint first.
- Review what they write for correctness and idiomatic Swift, and explain why.
- Do routine and boilerplate code yourself.
- Subagents only for the routine tasks (R1 to R8) in the roadmap, and only after the user approves the brief.

## Commands

- Core tests: `swift test --package-path Packages/IronLogCore`
- Everything: `scripts/test.sh`
- After editing `project.yml`, or adding or removing files in `App/`: `xcodegen generate`

## Conventions

- Swift 6 language mode, iOS 26 minimum, no third-party runtime dependencies.
- `Domain` imports only Foundation. Feature modules never import each other.
- SwiftData types stay inside `Persistence`; other modules use value types and repository protocols.
- Inject time (`now: () -> Date`); do not call `Date()` in logic.
- Add targets, types and protocols when a milestone first needs them.
- `IronLog.xcodeproj` is generated. Never edit or commit it.
- Signing values go in `Config/Local.xcconfig`, which is not committed.
