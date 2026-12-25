# Agent tasks

Rules for every task:

1. Work only in your assigned worktree and branch. Edit only the paths your brief says you own.
2. `Package.swift`, `project.yml`, `Domain/Models`, `Domain/Contracts` and `docs/` are read-only. If one is wrong or missing something, work around it if you can and report it. Do not change it.
3. Read `CLAUDE.md`, your brief and the specs it names before starting. The Swift code in `Domain` wins over the specs on exact signatures.
4. Write tests with Swift Testing. Test behaviour and edge cases, not getters. No sleeping in tests: inject time.
5. Run core tests with `swift test --package-path Packages/IronLogCore --jobs 3`. Other agents share this Mac.
6. No new dependencies, no `@unchecked Sendable`, no `try!` or force unwraps outside tests, no compiler warnings.
7. Commit to your branch in small commits ending with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`. Never push, merge, rebase or touch another branch or worktree. Do not change git config.
8. Do not start further agents.
9. Final report: what you built, test results as they actually are, decisions worth knowing, contract problems, and anything incomplete.

| Task | Scope | Status |
|---|---|---|
| [C1](C1-persistence.md) | Storage and exercise catalog | merged |
| [C2](C2-calculations-programs.md) | Records, plate calculator, progression engine | merged |
| [C3](C3-session.md) | Active workout session | merged |
| [C4](C4-backup-design.md) | Backup files, design components | merged |
| [L1](L1-workout.md) | Active workout screen | in progress |
| [L2](L2-exercises.md) | Exercise picker and list | in progress |
| [L3](L3-routines.md) | Train tab and routine editor | in progress |
| [L4](L4-history.md) | History | in progress |

L1 to L4 also follow [the shared screen rules](screens.md).
