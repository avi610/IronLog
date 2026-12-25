# Architecture

**Stack:** Swift 6 language mode, SwiftUI, Observation, SwiftData, Swift Charts, ActivityKit, WidgetKit, App Intents. No third-party runtime dependencies. XcodeGen generates the Xcode project, which is gitignored to avoid project-file merge conflicts.

```
IronLog/
  project.yml                      XcodeGen: app + widget extension
  App/                             composition root, tabs, navigation
  Widgets/{LiveActivity,Home}/     widget extension
  Packages/
    IronLogCore/                   iOS + macOS, so tests run with `swift test`
      Domain/                      value types, protocols, calculations
      Programs/                    progression engine, built-in programs
      Persistence/                 SwiftData, seed catalog
      Session/                     active workout store, completion flow
      Backup/                      JSON/CSV codecs, backup folder
      TestSupport/                 fakes and fixtures
    IronLogUI/                     iOS only
      DesignSystem/  SystemSurfaces/  ExercisePicker/
      FeatureWorkout/  FeatureRoutines/  FeatureExercises/  FeatureHistory/
      FeatureProgress/  FeaturePrograms/  FeatureSettings/
```

**Rules**

1. `Domain` imports only Foundation. All other modules depend on it.
2. SwiftData classes never leave `Persistence`. Everything else uses `Sendable` value types through repository protocols.
3. Feature modules do not import each other. Cross-feature navigation is passed in as closures and wired in `App`. `ExercisePicker` is the one shared UI module.
4. Every feature must run in previews and tests using `TestSupport` fakes.
5. Time and randomness are injected (`now: () -> Date`).
6. Store files live in the app sandbox. The widget never opens the database; it reads a small JSON snapshot from the App Group.

**Why repositories instead of `@Query`:** it costs some mapping code, but we can build the UI in M2 before persistence exists in M3, and most tests stay off the simulator.

