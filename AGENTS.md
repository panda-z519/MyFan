# MyFan Agent Guide

## Scope

This guide applies to the MyFan repository: a SwiftPM macOS project with a
menu bar app, a CLI, and a privileged XPC helper for Apple Silicon fan
control and live system stats (CPU, memory, network).

## Naming

- MyFan is the brand and the internal prefix: the .app bundle, display name,
  SwiftPM package and products (`MyFanCore`, `MyFanApp`, `MyFanCLI`,
  `MyFanHelper`), the `myfan` CLI, docs, and releases.
- The bundle ID `io.github.pandaz519.MyFan` and the helper label
  `io.github.pandaz519.MyFan.XPCHelper` must not change: renaming them breaks
  installed helpers, authorizations, and user settings.
- Do not mention other projects or authors in user-facing docs or the app;
  the only exception is the copyright notice MIT requires in LICENSE.

## Safety

- Fan control is hardware-sensitive. Default to read-only or dry-run behavior.
- Do not run automated 0 RPM or maximum RPM tests.
- Do not change persistent fan state without the maintainer's explicit
  live-test approval in the current thread.
- Do not request macOS permissions the code does not actually use.
- Do not store secrets, signing credentials, or Apple Developer account data
  in the repo.

## Architecture

- Prefer SwiftPM-first workflows unless an Xcode project is intentionally
  added.
- Keep SMC, fan, temperature, and curve logic in `MyFanCore`.
- Keep CLI behavior in `MyFanCLI`.
- Keep menu bar app code in `MyFanApp`.
- Share hardware logic through `MyFanCore`; do not duplicate SMC key handling
  in UI code.
- Never assume a specific chip generation or fan count: enumerate fans via
  `FNum`, convert percentages per fan, and treat fanless Macs as a valid
  state.

## macOS App Patterns

- Follow local macOS app patterns: `NSStatusItem` + `NSPopover`, accessory app
  behavior, and explicit settings windows.
- Design tokens and animation springs live in `MyFanApp/Support/Theme.swift`;
  use them instead of inline constants. Popovers, module details, and the
  settings window use the fixed-dark "Thermal HUD" look (`Theme.HUD`,
  `HUDPanelBackground`, `hudCard`); they do not follow light mode.
- UI strings are localized (en/es/zh-Hans) through `LocalizationManager` and
  `"key".localized`; add new strings to all three
  `Sources/MyFanApp/Resources/{en,es,zh-Hans}.lproj/Localizable.strings`
  (`LocalizationTests` checks key and format-specifier parity).
- Keep permissions honest and narrowly scoped.
- Use `SMAppService.mainApp` for start-at-login UX when feasible.
- Root SMC writes from the GUI must use the privileged XPC helper. Never fake
  success.
- The helper must expose only narrow fan-control actions. Never add generic
  shell execution. The one non-fan exception is `processUsage`: read-only,
  parameterless, returning only pid, CPU time, and memory footprint per
  process so the CPU/RAM rankings can include system processes. Do not grow
  it (no names, paths, arguments, signals, or per-pid inputs), and keep it
  off the serial fan command queue.
- Never store administrator passwords; use system authorization/helper
  installation instead.
- `@Published` emits on willSet: inside a Combine sink the stored property
  still holds the OLD value. Always act on the value the sink receives; if
  the handler must read other state from the publishing object, defer one
  runloop hop (`DispatchQueue.main.async`). This broke mode activation and
  menu bar settings rendering twice (2026-07-04, 2026-07-09).

## Menu Bar Performance (learned 2026-07-04)

The app runs in the background all day; every animation frame inside an
`NSStatusItem` forces AppKit to re-layout and re-snapshot the item, which once
held the app at ~80% of one core. Keep these rules:

- No continuous or implicit SwiftUI animations in menu bar label views; gate
  any motion behind `settings.performanceMode == .full` (Efficient is the
  default and must stay dry: one step per tick).
- Popover content must be lazy: build the `NSHostingController` on show and
  release it in `popoverDidClose`. A hosting controller that merely exists
  keeps its whole SwiftUI graph rendering while the popover is closed.
- After touching menu bar UI, verify idle cost with `sample <pid>` — seeing
  `NSStatusItem _updateReplicants` high in the profile means the item redraws
  too often. Idle target: a few percent of one core.
- Hard rule (2nd bite of the glyph-growth pattern, 2026-09-27): no
  `.contentTransition(.numericText())` or other per-frame text morphs in
  status item labels. The item renders SwiftUI text on the CPU and each
  in-between frame leaves CoreGraphics glyph bitmaps behind (Full mode grew
  ~1 MB/s). Prove memory with two `footprint <pid>` reads 90 s apart in Full.
- Never enumerate SMC keys per poll: readers that cache key discovery must
  live with the pooled client (`SMCPool`); a fresh `TemperatureReader` per
  tick held idle CPU at ~11% of a core on M1 instead of ~3%.

## Settings Window Layout (learned 2026-07-04)

The settings window is a fixed `SettingsLayout.windowSize` (1008x640): a
left tab sidebar plus all four tabs alive in one ZStack; the stack adopts
the WIDEST tab's minimum width, so one rigid row
(fixed frames + color swatches next to the Display sidebar) can push every
tab past the window paddings. Keep these rules:

- Every tab is pinned to `SettingsLayout.contentWidth` — do not remove that
  frame or replace it with `maxWidth: .infinity`.
- Audit any settings HStack whose fixed widths sum near the pane width;
  prefer flexible text columns over fixed frames.
- The integrated window pins frame `minSize == maxSize` plus a snap-back in
  `windowDidResize`: macOS can resize even non-resizable windows
  programmatically (edge tiling, toolbar reshapes) and programmatic
  `setFrame` bypasses min/max.
- Verify layout with a temporary env-gated self-screenshot
  (`NSView.cacheDisplay` to PNG) instead of eyeballing; remove the hook
  before committing. `cacheDisplay` cannot draw Liquid Glass buttons and
  paints a white veil over their pane — that is a capture artifact.
- Do not add `.fullSizeContentView` to the settings window: with the pinned
  SwiftUI root size it throws in AppKit's constraint pass and crashes.

## Build And Verification

- Standard local gate:

```bash
make ci-check
```

- `make ci-check` runs lint, `swift build`, and `swift test`.
- Use `./scripts/build_and_run.sh stage` / `run` for the GUI app bundle.
- Hard rule: the staged app binary must record the toolchain SDK
  (`vtool -show-build dist/MyFan.app/Contents/MacOS/MyFan` shows
  `sdk` equal to `xcrun --show-sdk-version`). Xcode 27 SwiftPM stamps the
  deployment target instead, and macOS then draws the app without Liquid
  Glass; `stage_bundle` rewrites it with `vtool`, so never drop that step.
- Use `make install-dev` for a signed local install to `/Applications`; menu bar
  managers can keep the icons visible only for apps there.
- Use `make format` / `make lint` before commits; optional Lefthook via
  `make hooks-install`.
- Preserve CLI verification with read-only and dry-run commands.
- Add or maintain focused tests for pure logic such as curve interpolation.

## Documentation

- Keep `CHANGELOG.md` updated for meaningful user-facing or safety-relevant
  changes under `Unreleased` until a versioned release is approved.
- Keep README safety notes aligned with the actual helper, mode, curve, and
  temperature behavior.
- Do not document raw SMC dumps, private local logs, or noisy one-off
  experiments; summarize durable findings only.

## Git

- Do not push, rebase, reset, delete branches, or create PRs unless the
  maintainer asks.
- Do not revert unrelated user changes.
- Use Conventional Commits.
