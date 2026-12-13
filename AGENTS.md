# vimXmac contributor instructions

## Project layout

- `vimXmac.xcodeproj` defines the macOS app, its `HintCore` library and tests, and the shared `vimXmac` scheme.
- `Sources/HintCore/` contains hint generation, input routing state, grid geometry, and configuration parsing.
- `Sources/vimXmac/` contains the macOS menu bar app, keyboard event tap, Accessibility scanner, and AppKit overlays. Keep the app native Swift/AppKit and dependency-free unless an explicit requirement changes this.
- `Resources/` contains the bundled defaults and app metadata. `scripts/` builds, signs, installs, and verifies the app.
- `docs/` is the build-free project website. The README shares its screenshot assets. Keep website asset URLs relative so the site works under a GitHub Pages project path.

## Runtime invariants

- Keep idle, command, scanning, hints, grid, and scroll states distinct. Pass idle typing through and suppress matching key-up and autorepeat for intercepted keys.
- Keep Accessibility traversal and target validation on the worker queue. Keep AppKit operations on the main thread. Cancel superseded scans and revalidate the target before acting.
- After attempting a semantic action, fall back to a physical click only if the result explicitly reports that the action is unsupported. An ambiguous result can mean the action already ran.
- Keep Accessibility coordinates and per-display AppKit coordinates explicit. Generate deterministic, unique, prefix-free hints and keep label placement stable during filtering.
- Never persist or transmit keyboard input, Accessibility titles, or sensitive UI content. Respect Secure Input and macOS permission gates.

## Verification

- Use the shared `vimXmac` scheme for build, run, and test.
- Run `./scripts/check.sh` on macOS to run the Xcode tests, build the release, and verify its signature.
- Run the relevant checks in [TESTING.md](TESTING.md) on a Mac. Report which native interactions you actually exercised.
- Preserve existing user configuration during installs. Keep `Resources/config.toml`, configuration defaults, tests, and documented keys in sync. Update the README and tests when behavior changes.
