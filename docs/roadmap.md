# Learning roadmap

## Progress

- [ ] M0. Toolchain and scaffold
- [ ] M1. Domain in plain Swift
- [ ] M2. Active workout screen, in memory
- [ ] M3. Persistence and crash recovery
- [ ] M4. A logger you can really use
- [ ] M5. Programs and progression
- [ ] M6. Live Activity, notifications and widgets
- [ ] M7. Progress and full backup
- [ ] M8. Hardening

### How each step works

1. **Concept:** I explain the one or two ideas the step needs, compared with general programming concepts you already know.
2. **Setup:** I add the surrounding code and, where it helps, failing tests that define the behaviour.
3. **You write:** a marked `TODO(you)` of about 5 to 20 lines. I give the goal, constraints and trade-offs, not the answer. I stop and wait.
4. **Review:** we run the tests and discuss correctness and idiomatic Swift. Ask for a hint at any time; I give a small one before a full solution.
5. **Commit:** one small commit per step, once you're happy with it.

I never fill in your `TODO(you)` unless you ask. If a step is dull or too hard, say so and we change the split.

### Milestones

Each ends with something that runs. Order matters: each one builds on the last.

#### M0. Toolchain and scaffold
- *You:* install Xcode 27.x (or at least 26.x) with a matching simulator runtime. Your Xcode 16.4 has the iOS 18.5 SDK and **cannot build for iOS 26**. Then run `sudo xcode-select -s /Applications/Xcode.app`, `sudo xcodebuild -license` and `brew install xcodegen`.
- *Me:* git repo, `project.yml`, both packages, a test script.
- *Learn:* apps, targets, packages, signing. **Result:** an empty app runs in the simulator and one test passes.

#### M1. Domain in plain Swift
- *Learn:* value types, enums, optionals, protocols, `Codable`, Swift Testing.
- *You write:* weight conversion, eligible-set filter, e1RM, volume.
- *Me:* type declarations, test cases. **Result:** tested domain rules with no UI.

#### M2. Active workout screen, in memory
- *Learn:* SwiftUI layout, `@State`, `@Binding`, `@Observable`, identity, previews.
- *You write:* the set row, `toggleSet`, the date-based rest countdown.
- *Me:* sample data, styling, number pad. **Result:** check off sets and see rest count down.

#### M3. Persistence and crash recovery
- *Learn:* SwiftData, actors, `Sendable`, `AsyncStream`, transactions, dependency injection.
- *You write:* one model-to-value mapping, `saveActive`/`loadActive`, the `finish` transaction, one in-memory fake.
- *Me:* schema versioning and the remaining mappings. **Result:** kill the app mid-workout and lose nothing.

#### M4. A logger you can really use
- *Learn:* navigation, forms, search, sheets, composing features without coupling them.
- *You write:* prefill priority, superset rest rule, PR detection, exercise picker.
- *Me:* routine editor, app wiring, basic JSON export so real data has a backup.
- *Agents:* **R1** exercise catalog and validator; **R2** history screens.
- **Result:** installed on your iPhone. Start logging real workouts.

#### M5. Programs and progression
- *Learn:* enums with associated values, pure state transitions, simulation tests.
- *You write:* linear success/failure/deload, percentage planning, the idempotency check.
- *Me:* double progression, run setup, wiring. *Agents:* **R3** program browser and detail screens.
- **Result:** finishing 5×5 updates the next session's weights.

#### M6. Live Activity, notifications and widgets
- *First:* a short test on your iPhone of App Groups, Live Activity buttons while locked and after termination, on your free account.
- *Learn:* app extensions, processes, `LiveActivityIntent`, timelines, shared containers.
- *You write:* the Complete set intent, the Lock Screen layout, the widget timeline provider.
- *Me:* activity lifecycle, notification scheduling. *Agents:* **R4** second widget and size variants.
- **Result:** complete a set from the Lock Screen.

#### M7. Progress and full backup
- *Learn:* Swift Charts, aggregation, security-scoped file access, safe imports.
- *You write:* the e1RM chart, import validation.
- *Me:* backup folder and rotation. *Agents:* **R5** CSV export; **R6** settings screens.
- **Result:** export, erase, import, identical history.

#### M8. Hardening
- *Learn:* UI testing, Instruments, accessibility.
- *You write:* one UI test; diagnose one slow path with Instruments.
- *Me:* a 1,000-workout / 25,000-set dataset. *Agents:* **R7** remaining UI tests; **R8** accessibility audit.
- **Result:** the four flows in "Verification" pass, and checking a set responds within 100 ms.

### Rules for routine agent work

- Agents start only after we have built an example of the same pattern, and after you approve the brief.
- One task = one branch = one git worktree, editing only the paths in its brief.
- Tasks in the same milestone (R5 and R6, R7 and R8) can run in parallel.
- You review each result with me; I point out what is worth learning from it. Tests must pass before merging.


## Risks

| Risk | Handling |
|---|---|
| Free-account installs expire after 7 days, so the app stops opening until reinstalled from Xcode | Reinstall **over** the existing app to keep data; automatic backups. The paid program removes the weekly cycle |
| App Groups on a free account not confirmed from Apple's table | Tested at the start of M6. If unavailable, only Home widgets are deferred; Live Activity does not need the App Group |
| Live Activity buttons may behave differently when the app is terminated | Same M6 test, on a real phone |
| Schema changes after you start logging real data at M4 | Versioned schema from M3; export before each upgrade |
| Learning pace stalls progress | Every milestone ends in a working app; the code split can change at any time |

## Verification

**Of each step:** its tests pass, you can explain why the code works, and the app still runs.

**Of the docs (on approval):** every v1 requirement in sections 1 to 5 maps to a milestone.

**Of the app:**
- `swift test --package-path Packages/IronLogCore`
- `xcodegen generate`, then `xcodebuild test -scheme IronLog -destination 'platform=iOS Simulator,name=<simulator>'`
- **Flow 1:** create routine → start → check sets → finish → appears in History and Progress.
- **Flow 2:** kill the app mid-workout → relaunch → same sets and rest timer.
- **Flow 3:** start 5×5 → complete a session → next matching session has the increased weight.
- **Flow 4:** export → erase → import → identical history.
- **On iPhone:** lock the phone, complete a set from the Live Activity, get the rest alert, confirm the set in the app.

## References

- [Apple membership comparison](https://developer.apple.com/support/compare-memberships)
- [Apple iOS capabilities](https://developer.apple.com/support/app-capabilities/)
- [Xcode system requirements](https://developer.apple.com/xcode/system-requirements)
- [Live Activity intent update thread](https://developer.apple.com/forums/thread/814198)
