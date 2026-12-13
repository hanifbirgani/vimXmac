# macOS smoke test checklist

Open `vimXmac.xcodeproj`, select **vimXmac → My Mac**, and press **⌘U** to test and **⌘R** to run. Use `./scripts/check.sh` and `./scripts/install.sh` to exercise the release installation. Run the following checks on a Mac with a physical keyboard before publishing a binary release.

| Area | Check | Expected |
|---|---|---|
| Permissions | Launch before granting Accessibility | The menu bar icon shows `!`, the menu asks for permission, and normal typing works |
| Permission changes | Grant Accessibility to the running app. If prompted for Input Monitoring, grant it too and relaunch if macOS asks | The menu identifies the outstanding permission. Once the keyboard listener starts, the menu shows Ready and `!` disappears |
| Permissions | Grant Accessibility and, if necessary, Input Monitoring | Icon indicates ready and both global hotkeys work |
| Menu bar | View the status item against light and dark menu bars | The original ASDF artwork follows the system tint and stays legible |
| Normal input | Type text in TextEdit, Terminal, and Neovim with mode off | Text is unmodified |
| Hints | Finder window with toolbar/sidebar/files; Ctrl+Space | Labels on exposed visible targets; typing a label acts once |
| Window scope | Show two Finder windows and a TextEdit window side by side. With Finder active and `include_system = false`, open hints using the default scope. Then set `window_scope = "systemwide"`, reload, and open hints again | The default labels the focused Finder window. Systemwide scope labels all three windows, and a background TextEdit control can be selected without switching apps first |
| Window visibility | In systemwide scope, partly cover one window, fully cover a second, and minimize a third | Exposed controls in the partly covered window can be labeled; covered controls and minimized windows receive no labels |
| Hint activation | With Finder focused, press Ctrl+Shift+Space, release the modifiers, then press f and wait for the scan | Hints or the fallback grid appears |
| Prefix | Type first letter of a multi-letter hint, then Backspace | Nonmatches disappear and reappear; label positions remain stable |
| Key repeats | Hold final hint key and release | No stray letters in the target application |
| Cancel | Esc during scanning, hints, grid, command or scroll | Overlays disappear; typing resumes |
| Held key | Hold a normal typing key, activate hints, then release it | Repeats and key-up of the already-passed key are not intercepted |
| Scroll repeats | From command mode, hold j, cancel scroll, re-enter while j remains held | Scrolling repeats on first entry and stops on cancel. Old repeats stay suppressed until release. |
| Shifted digit | On a US layout, configure `ctrl+shift+1` and press it | The shortcut activates even though Shift+1 normally types an exclamation mark |
| Physical mouse | Click elsewhere while hints are active | Overlay disappears; physical click passes through |
| Pending action | With a slow target, press Esc or switch application during validation | No queued click after cancellation; already posted events cannot be undone |
| Drag cancellation | Cancel or quit during a disposable drag | Synthetic mouse-up is sent at the last position; no stuck mouse button |
| Dense hints | Filter and backspace with hundreds of labels, including on a second display if available | Placement stays fixed on each display |
| Commands | Double, right, hover and focus using a disposable Finder folder / TextEdit | Appropriate action takes place |
| Continuous | Use c, click two safe controls, then Esc | Fresh hint scan after each click in same app |
| Drag | Drag a temporary file between two disposable Finder folders | Source selected before destination; drag ends with mouse-up |
| Grid | On a harmless canvas, zoom until the marker appears, press Backspace, reselect and press Return | Backspace restores nine cells. Return clicks the selected center. |
| Scroll | Hover over a scroll area; s, j/k and Ctrl+d/u | Area scrolls, normal typing resumes after Esc |
| App switch | Cmd+Tab or AeroSpace switch while labels visible | Mode cancels rather than acting on the old window |
| System UI | Test Dock, menu bar, menu items and System Settings | Exposed elements work or grid is usable; note unsupported surfaces |
| Displays | Use two displays with negative coordinates, Retina/non-Retina, vertical layout | Overlay on correct display; grid click lands in intended cell |
| Full screen | Enter full-screen Safari and switch Spaces | Mode cancels on Space changes; test overlay in full-screen app |
| Exclusions | In systemwide scope, configure Terminal exclusion and reload, leaving a Terminal window visible behind another app | Terminal gets no hints and hotkeys pass through when Terminal is active |
| Configuration | Set malformed color or duplicate shortcuts | Error appears; last valid config is retained |
| Security | Enable Secure Input while hints are visible, then try the menu and shortcuts | Hints close, navigation pauses, and the menu reports Secure Input. Disable it and confirm shortcuts work again. |
| Stale element | Hide or move a target after hints appear | Revalidation rejects stale target rather than blindly clicking |
| Restart | Quit and launch installed bundle again | Stable configuration; permissions recognized or re-requested |

If build fails, copy the first full Swift compiler error, including file and line. If hints do not show, confirm the status icon, permissions, hotkey conflicts, and focused app; try command mode → grid. Console.app can show vimXmac configuration errors. Never test destructive controls, irreversible actions, or real transactions during initial validation.
