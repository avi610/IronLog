# Roadmap

## Progress

- [x] Setup: toolchain, repo, app and core package compile
- [x] 1. Foundation: shared types, protocols, fakes, screen designs
- [x] **Checkpoint 1:** user approves the data model and main screens
- [ ] 2. Core: storage, calculations, progression, session, backup codec, exercise catalog, design components
- [ ] 3. Working logger: active workout, routines, picker, history, basic export
- [ ] **Checkpoint 2:** user installs on iPhone and logs a real workout
- [ ] 4. Programs, progress charts, settings, full backup, Live Activity, widgets
- [ ] **Checkpoint 3:** user tries programs, Lock Screen buttons and widgets on the phone
- [ ] 5. Hardening: UI tests, accessibility, 1,000-workout performance
- [ ] **Checkpoint 4:** user accepts v1

Step 4 begins with a device test of App Groups and Live Activity buttons on the free account.

## Risks

| Risk | Handling |
|---|---|
| Free-account installs expire after 7 days, so the app stops opening until reinstalled from Xcode | Reinstall **over** the existing app to keep data; automatic backups. The paid program removes the weekly cycle |
| App Groups on a free account not confirmed from Apple's table | Tested early in step 4. If unavailable, only Home widgets are deferred; Live Activity does not need the App Group |
| Live Activity buttons may behave differently when the app is terminated | Same step 4 test, on a real phone |
| Schema changes after you start logging real data at checkpoint 2 | Versioned schema from the first release; export before each upgrade |

## Verification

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
