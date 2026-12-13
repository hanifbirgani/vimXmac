# vimXmac

**Click, drag, and scroll across macOS with Vim-style keyboard shortcuts.**

Press **Control + Space** to put yellow letter hints on buttons, links, and other controls. Type a hint to click its target. If a canvas or custom toolbar has no hint, press **Tab** to zoom in with a grid and click anywhere on screen.

vimXmac is a native Swift and AppKit menu bar app for macOS 13 or later. It’s an MIT-licensed prototype with no third-party dependencies.

[Download for Apple silicon](https://github.com/hanifbirgani/vimXmac/releases) · [Build from source](#build-from-source) · [Keyboard shortcuts](#keyboard-shortcuts) · [Configuration](#configuration)

![Yellow keyboard hints over folders, sidebar items, and the New Folder button in a sample window](docs/images/click-hints.png)

## Install

### Homebrew on Apple silicon

```sh
brew install --cask hanifbirgani/vimxmac/vimxmac
```

Open vimXmac from Applications and [enable Accessibility](#enable-accessibility). The cask installs the same ad hoc-signed release as the manual download. If Gatekeeper blocks launch, [build from source](#build-from-source).

### Download the app

1. Open [GitHub Releases](https://github.com/hanifbirgani/vimXmac/releases) and download **vimXmac-macOS-arm64.zip** under **Assets**.
2. Unzip the file, drag **vimXmac.app** into **Applications**, and open it.
3. Look for the **ASDF** icon in the menu bar and [enable Accessibility](#enable-accessibility).

GitHub Actions builds and tests each tagged release. The release notes link to the build run so you can check which commit produced the ZIP. The app uses an ad hoc signature and lacks Apple notarization. If macOS blocks the download, you can build it locally.

### Build from source

With Xcode 15 or later installed, select Xcode under **Xcode → Settings → Locations → Command Line Tools**. Quit any running copy of vimXmac and run this from the repository root.

```sh
./scripts/install.sh
```

The installer builds and opens `~/Applications/vimXmac.app`. It preserves your settings in `~/.config/vimXmac/config.toml`. If you’re upgrading from KeyHint, copy your settings there before installing.

To run directly from Xcode, open [vimXmac.xcodeproj](vimXmac.xcodeproj), select the **vimXmac** scheme and **My Mac**, then press **⌘R**. To build just the bundle at `dist/vimXmac.app`, run `./scripts/build.sh`.

### Enable Accessibility

1. In **System Settings → Privacy & Security**, open **Accessibility** or **Device Control and Data Access**.
2. Enable the copy of vimXmac you launched. For an Xcode build, right-click **Products → vimXmac.app** in Xcode and choose **Show in Finder** to locate it.
3. If prompted, enable **Input Monitoring** and reopen the app. You can also choose **Grant Input Monitoring permission** from the menu bar.

A **!** on the menu bar icon means a permission or the keyboard listener is unavailable. Rebuilding or switching copies can require granting permissions again.

**Privacy.** vimXmac uses Accessibility to find controls and a local keyboard listener to match shortcuts. Ordinary typing passes through while idle. The app never logs keystrokes, sends data over the network, or records the screen. Navigation pauses while macOS Secure Input is active. You can review the [app code](Sources/vimXmac/), [build workflow](.github/workflows/ci.yml), and [website source](docs/).

## Try it in Finder

1. Press **Control + Space** and look for the yellow hint on a folder.
2. Type its letters without Shift. For example, if the hint reads **AS**, type `a` then `s`. The first letter filters the hints and the last one selects the folder.
3. To open the folder, press **Control + Shift + Space**, release the keys, press **Shift + F**, then type the folder’s new hint.

If **Control + Space** switches input sources, change the shortcut in macOS Keyboard settings or in the [vimXmac configuration](#configuration). Check for duplicate bindings in AeroSpace or Hammerspoon too.

## Keyboard shortcuts

| Key | Action |
| --- | --- |
| **Control + Space** | Show click hints in the focused window. Press again to cancel. |
| **Control + Shift + Space** | Enter command mode. |
| **Tab** | Switch from scanning or hints to the grid, keeping the selected action. |
| **Backspace** | Delete a hint letter. With an empty prefix, zoom out one grid level. |
| **Esc** | Cancel navigation or a queued action before it starts. |

### Commands

Press **Control + Shift + Space**, release the keys, then type a command. Uppercase commands use Shift. For a right-click, for example, press `r` and type the target’s hint.

| Command | Action |
| --- | --- |
| `f` / `F` | Click / double-click |
| `r` | Right-click |
| `v` | Move the pointer to a target |
| `t` | Focus a control, clicking if needed |
| `c` | Click repeatedly, refreshing hints after each click in the same app |
| `d` | Drag by selecting a source and then a destination |
| `m` / `M` | Open the grid for a click / right-click |
| `s` | Enter scroll mode at the pointer |
| `h` / `j` / `k` / `l` | Enter scroll mode and scroll left / down / up / right |
| `i` | Leave command or scroll mode |

Hold a direction key to scroll continuously, even when entering **scroll mode** directly from command mode. Use `Ctrl+d` or `Ctrl+u` for larger steps and `gg` or `G` for a large jump toward the top or bottom. To scroll a specific pane, move the pointer there with `v` first.

### Mouse grid

Press **Tab** while hints are visible to split each display into nine cells. The grid also opens automatically when the scan finds no controls.

Type the label of the cell containing your target. Keep zooming until the center is over the target, then press **Return** to perform the action. At maximum zoom, a small marker replaces the grid. Use **Backspace** to zoom out. When dragging, you can switch to the grid for either endpoint.

![A nine-cell grid with a keyboard label at the center of each cell](docs/images/mouse-grid.png)

## Configuration

Choose **Open configuration** from the menu bar to edit `~/.config/vimXmac/config.toml`. Save the file and choose **Reload configuration**. If validation fails, vimXmac keeps your last valid settings.

To show hints across visible windows on all displays, change `window_scope` to `"systemwide"`. To keep shortcuts available to Terminal, set `excluded_apps = ["com.apple.Terminal"]`.

<details>
<summary>All default settings</summary>

```toml
alphabet = "asdfghjklqwertyuiopzxcvbnm"
hint_shortcut = "ctrl+space"
command_shortcut = "ctrl+shift+space"
font_size = 14
background = "#FFD54A"
foreground = "#161616"
scroll_pixels = 85
max_hints = 350
scan_seconds = 1.2
window_scope = "focused"
include_system = true
prefer_ax_press = true
excluded_apps = []
```

</details>

The [configuration file](Resources/config.toml) supports a flat TOML subset with strings without escapes, numbers, booleans, one-line string arrays, and comments. Table headers and multiline values are unsupported.

Use at least nine unique lowercase ASCII letters/digits for `alphabet`. Shortcut modifiers include `ctrl`, `shift`, `cmd`, `alt` (or `option`). End the shortcut with `space`, an ASCII letter, or a digit. The two shortcuts must be different and include Control, Command, or Option. Shortcut letters follow the current keyboard layout; Space uses its keycode. Commands other than the two activation shortcuts are fixed in this release. vimXmac skips windows from `excluded_apps` and passes shortcuts through when an excluded app is active.

`window_scope` defaults to `"focused"`, including for existing configs that omit it. Set it to `"systemwide"` to include visible controls in background windows on the current desktop. In either scope, `include_system` adds the front app menu bar, Dock, SystemUIServer and Control Center where their Accessibility trees are exposed.

The scanner checks the `scan_seconds` budget between Accessibility calls. A single call can outlast the remaining budget. Increasing it may expose more elements on large web pages. With `prefer_ax_press` enabled, vimXmac checks whether the selected control supports semantic clicking when you activate it. To force mouse clicking, set it to `false`.

## How it works

The [Accessibility scanner](Sources/vimXmac/Accessibility.swift) looks for visible controls on a worker queue. [HintCore](Sources/HintCore/) assigns unique labels, and [AppKit overlays](Sources/vimXmac/Overlay.swift) keep them in place as you type.

Before acting, the [controller](Sources/vimXmac/Controller.swift) rechecks the target’s position and visibility. If a control explicitly reports that it doesn’t support an Accessibility press, vimXmac falls back to a mouse click. An ambiguous result stops the action to avoid clicking twice.

Physical clicks and app or Space changes cancel navigation. Escape can cancel a queued action until dispatch. Once an action starts, vimXmac can’t undo it.

### When hints miss a target

Some web pages, Electron apps, custom controls, floating panels, and system menus expose limited Accessibility information. A scan can also run out of time, and dense layouts can produce overlapping hints. Use **Tab** for a coordinate-based click, or increase `scan_seconds` for large pages.

### Scan diagnostics

Quit vimXmac and run the installed copy from Terminal.

```sh
VIMXMAC_DEBUG=1 ~/Applications/vimXmac.app/Contents/MacOS/vimXmac
```

Diagnostics report elapsed time, target count, and cancellation status. They omit key text and Accessibility titles.

## Uninstall

Quit vimXmac from the menu bar and delete the app from `/Applications` or `~/Applications`. You can revoke permissions in System Settings and delete `~/.config/vimXmac/` to remove your settings. vimXmac installs no background service or launch agent.

## Development

Run `./scripts/check.sh` to run the Xcode tests, build the release, and verify its signature. Press **⌘U** in Xcode to run just the tests. These cover hint selection, input routing, grid geometry, window occlusion, and configuration validation.

The [GitHub Actions workflow](.github/workflows/ci.yml) runs the same checks on macOS. To publish the ZIP to GitHub Releases, push a tag matching the app’s marketing version, such as `v0.2.1` for version `0.2.1`. To sign a local build with a stable identity, set `VIMXMAC_SIGN_IDENTITY`.

See the [manual test checklist](TESTING.md), [benchmarks](benchmarks/), and [changelog](CHANGELOG.md).

### Project website

The [static website](docs/index.html) lives in `docs/`. Preview it locally with `python3 -m http.server 8080 --directory docs`, then open `http://localhost:8080`.

| Host | Deployment settings |
|---|---|
| GitHub Pages | In the repository's Pages settings, choose **Deploy from a branch**, select `main` and `/docs`, then save. |
| Cloudflare Pages | Connect the repository, choose `main`, set the build command to `exit 0` and the output directory to `docs`. |

The site uses only HTML, CSS, and local images, so you can also upload the contents of `docs/` to another static host.

## License

[MIT](LICENSE)
