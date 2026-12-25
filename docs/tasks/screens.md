# Shared rules for the screen tasks (L1 to L4)

Read `docs/specs/product.md`, `docs/tasks/README.md`, `App/RootView.swift` (how your screen is used) and the `DesignSystem` module.

- **Interfaces are fixed.** Keep the public initialisers in the stub files exactly as they are; replace the stub bodies. The app already uses them.
- **Match the approved look.** `*Design.swift` files hold the approved designs. Rework them into the real screens, then delete them. Kanagawa wave through `Theme` only. Use `.screenContent()`, `.buttonStyle(.primary)` / `.secondary`, `EmptyState`, `ErrorBanner`, `NumberField`, `NumberPad` and `Format` instead of making your own. Every sheet you present needs `.themed()`.
- **State:** put logic in a `@MainActor @Observable` model that takes the `Domain` contracts, keep views thin, and test the model. Follow repository streams for as long as the screen is visible; they emit the current value first.
- **States to handle:** loading (nothing flashes), empty, populated, and errors, with a way to retry or dismiss. Failed saves must never look like success.
- **Accessibility:** VoiceOver labels and values, 44-point targets, and layouts that work at the largest Dynamic Type size.
- Destructive actions ask first, unless they can be undone.
- Sentence case. Plain, short wording.
- Exercise names come from the catalog including archived ones, so old data always shows names. Archived exercises are hidden from pickers and lists by default.
- Backups require unique IDs, so anything you copy needs new IDs all the way down.
- Previews use `InMemoryStore` and `Fixtures`.

**Checking your work**
- Core and UI tests: `IRONLOG_SIMULATOR=IronLog-<task> scripts/test.sh` after creating your own simulator of that name (iPhone 18 Pro). Delete it when finished, and touch no other simulator.
- Run the real app on it and use your screen. Other screens are stubs until their tasks merge, so temporary uncommitted changes to `App/` for seeding or navigation are fine. Never commit them.
- Take screenshots at normal and largest text size, look at them, and fix what is wrong. Save them in `/private/tmp/claude-501/s/809414690819/scratchpad/<task>/`.
