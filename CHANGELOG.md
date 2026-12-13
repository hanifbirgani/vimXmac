# Changelog

## Unreleased

- Rename the app and Xcode project to vimXmac. The configuration lives under `~/.config/vimXmac/`.
- Use the supplied app icon in the macOS bundle and tint the same ASDF artwork in the menu bar.
- Build and test vimXmac using a shared macOS Xcode scheme. The local installer and CI use the same project.
- Defer Accessibility action lookups for known control roles until click selection, and skip action discovery for clipped or duplicate candidates.
- Deduplicate targets by rounded geometry without formatting coordinate strings.
- Update only the visible prefix during hint filtering and skip character conversion on the default Space shortcuts.
- Archive the signed macOS CI build so downloads preserve the executable bit.
- Check that the bundled configuration parses to the same defaults as the app.

## 0.2.1

- Explicitly import CoreGraphics in geometry-using Swift files (conditionally in portable code and tests), addressing the reported macOS `CGRect.width` compile error.
- Use `rect.size.width` and `rect.size.height` and compute grid cell dimensions once before mapping.

## 0.2.0

- Fix key-up and autorepeat routing across mode transitions; scroll repeats stop when the mode exits, and `gg` requires separate presses.
- Cancel pending scans/actions on app, Space, display changes, physical clicks, Escape or an activation shortcut. Recheck the frontmost process before dispatch. Already-dispatched events are not reversible.
- Release a synthetic drag at its last position on cancellation and defer normal application termination until action work has completed.
- Avoid ambiguous focus-action fallback clicks and revalidate a target before retrying an unsupported AX action. Require the accessibility hit to be the selected element or its descendant.
- Batch AX metadata calls, cap child retrieval, start the scan deadline before root discovery, compare AX elements for equality rather than using their hashes alone.
- Cache hint placement between prefix keystrokes and reuse hidden overlay panels; bound grid refinement.
- Replace linear hint matching with precomputed prefix and exact-code indexes.
- Expand automated coverage from four to thirteen tests; add debug/release verification and macOS/Linux CI workflow.

## Verification

The 13 core tests passed in debug and release on Linux x86_64 with Swift 6.2.1 and on macOS arm64 with Swift 6.4.2. The signed native build launched on macOS arm64. Finder hint activation still needs a successful physical keyboard smoke test.

Core microbenchmark, compiled with `swiftc -O`, 350 generated hints, 17,500 full code selections per run, median of five runs: v0.1.0 0.113434 s; v0.2.0 0.004022 s (approximately 28.2x faster lookup in this workload). Both checksums: 15268750. Index construction is excluded, and this is not an end-to-end macOS latency or CPU benchmark. The source of the workload is in `benchmarks/main.swift`; see `benchmarks/README.md` for reproduction.

## Known limitations

AX deadlines are cooperative, so individual calls may extend past the requested deadline. Some apps expose incomplete or stale accessibility trees. Grid mode provides a coordinate-based fallback. See [TESTING.md](TESTING.md) for hardware and permission checks.
