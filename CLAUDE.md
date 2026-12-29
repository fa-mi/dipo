# DiPo — working notes for Claude

## The palette is frozen

**Do not change any existing colour value. Ask first, every time.**

That covers:

- every token in `AppTheme` (`AppTheme.swift`) — surfaces, semantic colours, `onVividFill`, `accentTrack`, `voiceGlow`;
- every category hue in `TxCategory.iconBg` (`DataLayer.swift`).

These were settled deliberately — the emerald `#1DB87A` is DiPo's original green, kept over every alternative tried since, and the other hues were fitted around it in one lightness band so none of them looks heavier than it. Reasoning for each sits in the comments beside the values.

This applies no matter how a task is phrased. A redesign, a revamp, "make it match this reference", a contrast complaint, an accessibility pass — none of them is permission to edit a value here. Adding a *new* token for something that has no colour yet is fine; changing one that exists is not.

If a change genuinely looks necessary, say so and name it precisely — which token, from what to what, and why — then wait for an answer. `DiPoTests/PaletteLockTests.swift` pins every value, so an accidental edit fails that test.

**What is always fine without asking:** using an existing token in a new place, opacity or blend of a token at a call site, and choosing *which* token a new element should use.

## Colour use: 60/30/10

The palette says which colours exist; this says where they go.

- **60, the ground:** `bg` and the card surfaces. Most of every screen is neutral.
- **30, the ink:** `textPrimary` and `textSecondary`. A figure is ink unless its colour says something.
- **10, the green:** `accent` marks what to press and money coming in. Each screen, sheet or card gets one green action: the main filled button, the selected or "on" state, progress toward a goal, an income figure. A second action beside it is neutral (`cardMid` fill, ink label), never another hue.
- **Every other hue means something:** red for money out, over a limit, or delete; orange for "needs attention"; blue for information. Purple and the category hues name a category or a feature (the credit card's "Kredit" badge). They go on that icon or badge, not on its buttons, fields, bars or panels. Royal is named in gold (`royalGoldText`, through `PremiumPlan.royal.color`): its crown, its name and its padlocks; Free stays green (ADR-045).
- **For Royal, the "10" is gold: what to press and what is chosen, on every screen (ADR-058).** A filled action button takes `.brandFilled(in:enabled:)`; a chosen chip, pill or row takes `BrandTint.current.mark` with its label in `.onMark`; a tick or chosen icon on a card, a toolbar action's label ("Selesai", edit) and the main account's "Utama" take `.chosenInk`; a `Toggle` or `Picker` takes `.brandControlTint()` and a `DatePicker` `.brandCalendarTint()`. `DiPoSwitch` and `SlidingSegments` do it themselves. Free looks exactly as before. Green that means money (income, a gain, "above cost", payday), progress toward a goal and the green of "done" stay green on both plans. Red, orange and blue keep their meanings.
- Before giving something a colour, look at it without one. If it still reads, leave it ink.

This doesn't reopen the frozen palette, and it doesn't give licence to strip colour. Icons, category circles and cards keep their colours: the washed-out minimal pass (#166–#180) was reverted for looking bad. The rule only decides which existing token a new or misused element takes.

## Other standing rules

- **Never boot the iOS Simulator.** Verify with headless `xcodebuild … build`. For visual work, render the geometry as HTML/SVG in the browser pane and look at it before writing Swift.
- **Do not commit** `DiPo.xcodeproj/project.pbxproj`, `DiPo.xcodeproj/xcshareddata/xcschemes/DiPo.xcscheme` or `DiPo/Info.plist` — those are Fahmi's working files.
- **New Swift files go in `DiPo/`.** That folder is a synchronised group, so files are picked up automatically; a file at the repo root has to be registered in the pbxproj by hand.
- **No `NSLocalizedString`.** There are no `.strings` files; every string goes through `loc()` and the tables in `LanguageManager.swift`, and both tables must stay in step.
- **When adding a `@Model`**, add it to the schema in `DiPo/SchemaVersions.swift` *and* to `BackupService` — export, both restore wipes, and both restore inserts. A backup that silently omits a feature is worse than one that fails.
- **The outside SDKs have their own tests.** `SDKSetupTests` checks each SDK is wired in (config file, keys, URL schemes, push delegates). `FirebaseEmulatorTests` sends real Auth and Firestore requests to the Firebase emulator in the `sdk-emulator` CI job (project `demo-dipo`, never the real one). Tests reach the SDKs through `DiPo/SDKProbe.swift`, which is Debug-only; the test target isn't linked to the SDKs. A new Firestore document the app writes should get a round trip there.
- **A test run stays off production.** XCTest launches the app itself; `RunContext.isUnderTest` (DiPo/RunContext.swift) is then true and the launch skips every call to a real service (anonymous Firebase sign-in, Firestore listeners, RevenueCat, push, FX and holiday fetches), with crash reports and push auto-init off. So do calls a screen makes as it appears: `PriceService.refresh` returns without fetching. A new launch-time or on-appear network call goes behind `RunContext.isOnline`, and any `Purchases.shared` use checks `Purchases.isConfigured` first.
- **SDK failures go to Crashlytics through `CrashReporter.recordSDK(error, at: "area.action")`**, which sends only domain, code and the label (never the message or userInfo, which can hold an email) and skips offline errors and cancelled purchases. Use it in a `catch` or listener error next to the `print`; each label is used once (`SDKErrorReportTests`).
- **Credit-card purchases are spending wherever a period is read** (Home's period card, Statistics, Smart Budget, the Siri summary, the monthly recap): `MainCard.creditCardSpending` / `budgetSpendingTransactions`. Balances and cash books stay the pot's cash; `PeriodCashBook` takes the card rows as `cardSpending` and adds them back to its end as `onCard`. Paying the card's bill is a transfer, so nothing counts twice.
- **The Apple Watch app shows only what the iPhone sends.** `WatchSnapshot` (DiPo/WatchSnapshot.swift) is the contract: the watch app and its complications keep copies with the same field names, and `WatchSnapshotTests` checks them. The watch has no string tables, so its words go in the snapshot's `labels`, in both language tables. Entries logged on the watch are saved by `WatchBridge.save`, through the Siri intent's helpers.
- **Any change to a `@Model`'s stored shape is a new schema version.** That means a property, relationship or `@Attribute` added, removed, renamed or retyped, or a model added or removed. The store opens through a migration plan, and a store matching no listed version does not open: users land in StoreRecovery's quarantine. Follow the steps at the top of `DiPo/SchemaVersions.swift`. `SchemaFingerprintTests` fails when the models change and the version didn't.
