<p align="center">
  <img src="docs/banner.png" alt="NBar — your menu bar, in a column" width="100%">
</p>

<p align="center">
  <a href="https://github.com/jackzhoumg/nbar/releases/latest"><img src="https://img.shields.io/github/v/release/jackzhoumg/nbar?label=download&color=6f5cff" alt="Latest release"></a>
  <a href="https://github.com/jackzhoumg/nbar/actions/workflows/ci.yml"><img src="https://github.com/jackzhoumg/nbar/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-native-orange?logo=swift&logoColor=white" alt="Swift">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"></a>
</p>

<p align="center"><b>English</b> · <a href="README.zh-CN.md">简体中文</a></p>

---

The notch ate your menu bar. NBar gives it back.

Every MacBook with a notch has the same quiet bug: once you run enough apps, their menu bar icons slide under the notch and disappear. Hidden Bar and friends tuck them away, but expanding them lays them out in a row again, and the row hits the notch again.

**NBar turns the menu bar sideways.** Every third-party icon lives in one clean, searchable column that drops down from the menu bar. Pick one and its own menu opens right where you are. Close the menu and it goes back into NBar. No row, no notch, no limit.

<p align="center">
  <img src="docs/panel-light.png" alt="NBar's panel" width="340">
  &nbsp;&nbsp;
  <img src="docs/panel-dark.png" alt="NBar's panel in dark mode" width="340">
</p>

## Highlights

- **A column, not a row.** Ten icons or fifty, the list scrolls. Width and the notch stop mattering.
- **The real menu, in place.** NBar presses the original item, so you get the app's own menu, not a launcher. Right-click a row for the app's right-click menu.
- **Two groups, drag to choose.** Icons collapsed into NBar on top, icons kept in the menu bar below. Drag a row from one group to the other and NBar moves the real icon.
- **Takes over «.** On macOS 27, NBar collapses icons into the system overflow and puts its own mark on the « button. One click shows NBar's list instead of spreading everything across the bar.
- **Sets itself up.** A short guide walks through permission, and NBar moves its own icon into place. No ⌘-dragging required.
- **Leaves the system alone.** Battery, Wi‑Fi, clock, Control Center, input sources, Siri and Spotlight stay where Apple put them.
- **Built for more than one display.** Collapses on the display with the notch and shows its mark everywhere else, or follows the mouse if you prefer.
- **Keyboard first.** Click the mark and type. ↑↓ to choose, ↩ to open, Esc to close.
- **Feels like macOS.** Liquid Glass on macOS 26 and later, native menus, system accent color, light and dark mode, VoiceOver actions.
- **Small and private.** Native Swift and AppKit, universal binary, no dependencies, no network access, no analytics.

## Install

### Homebrew

```bash
brew tap jackzhoumg/nbar https://github.com/jackzhoumg/nbar
brew trust jackzhoumg/nbar
brew install --cask nbar
```

### Download

Grab `NBar-<version>.dmg` from the [latest release](https://github.com/jackzhoumg/nbar/releases/latest) and drag NBar into Applications. Every commit to `main` also refreshes a [nightly build](https://github.com/jackzhoumg/nbar/releases/tag/nightly).

> [!NOTE]
> NBar is signed with the project's own certificate, not an Apple Developer ID, so the first launch needs one confirmation: open **System Settings → Privacy & Security** and click **Open Anyway**. Because the certificate never changes, macOS keeps NBar's permission across updates.

### Build from source

Requires the Xcode Command Line Tools.

```bash
git clone https://github.com/jackzhoumg/nbar.git
cd nbar
scripts/setup-signing.sh   # once: a stable local signing identity
make install
```

## Getting started

NBar opens a short guide on first launch:

1. **Permission.** Click **Open Accessibility Settings** and switch NBar on. NBar continues by itself.
2. **Placement.** Click **Place it for me** and NBar moves its icon next to the input source. If its icon starts out inside «, click « once and NBar takes it from there.
3. **Done.** Click NBar's mark, where « used to be, to open the list.

<p align="center">
  <img src="docs/onboarding.png" alt="The first-run guide" width="520">
</p>

## Using NBar

| To | Do |
| --- | --- |
| Open the list | Click NBar's mark in the menu bar |
| Open an app's menu | Click its row, or select it and press ↩ |
| Open an app's right-click menu | Right-click its row |
| Keep an icon in the menu bar | Drag its row to **In the menu bar**, or choose it from the row's ⋯ menu |
| Put it back | Drag it to **Collapsed in NBar** |
| Pin an icon to the top of the list | ⋯ → Pin |
| Change settings | The gear in the panel, or right-click NBar's mark |

NBar's interface is in Simplified Chinese for now; the labels above are translations.

## How it works

NBar uses only public macOS APIs.

| Step | What NBar does |
| --- | --- |
| Find | Reads each app's status items through the Accessibility attribute `AXExtrasMenuBar`. |
| Open | Performs `AXPress` or `AXShowMenu` on the item. Its menu opens even while the icon is collapsed. |
| Collapse | Widens NBar's own status item to fill the space between the notch and NBar. macOS 27 moves the icons that no longer fit into its overflow. NBar waits for each reflow to settle and never grows past the space beside the notch. |
| Take over « | Draws NBar's mark over the overflow button and catches clicks on it with an event tap. |
| Rearrange | macOS has no API for the order of menu bar icons, so NBar performs the same ⌘-drag a person would, then checks the result. |

NBar controls other apps' interface elements, so it cannot run in the App Sandbox and cannot be sold on the Mac App Store. Ice, Bartender and other menu bar managers are distributed outside the App Store for the same reason.

## Compatibility

| | macOS 14–26 | macOS 27 |
| --- | :---: | :---: |
| Column of every icon, with search and pins | ✓ | ✓ |
| Open an icon's menu and right-click menu, even under the notch | ✓ | ✓ |
| Collapse the original icons and take over « | | ✓ |
| Keep icons in the menu bar, place NBar automatically | | ✓ |

Tested on a 14-inch MacBook Pro with macOS 27 and an external display.

## Privacy

NBar reads the titles and positions of menu bar items so it can list, open and arrange them. Everything stays on your Mac. NBar makes no network requests and stores only your preferences: pinned items, the collapse setting, the display mode and launch at login.

## Known limitations

- The list shows each app's icon, not its live menu bar glyph, such as a network speed or CPU reading.
- An icon can only be moved while macOS draws it somewhere. On a crowded built-in display some icons never fit; connect a display, or quit a few menu bar apps, to move those.
- With several displays, a few apps open their menu on the display where they last drew their icon.
- The space right of the notch is small. NBar refuses to keep more icons there than fit, because macOS would push NBar itself into «.
- Collapsing depends on how macOS 27 lays out the menu bar and may need adjusting for future versions.

## Development

```bash
make check    # logic checks
make app      # build build/NBar.app for this Mac
make install  # build, install to ~/Applications and launch
make e2e      # drive the real menu bar against the installed NBar; hands off while it runs
make e2e ARGS="soak 30"  # watch the menu bar for 30 minutes
make dmg      # universal build, packaged as build/NBar-<version>.dmg and .zip
```

macOS ties the Accessibility permission to an app's code signature. `scripts/setup-signing.sh` creates a stable self-signed identity in its own keychain file, and the build scripts use it automatically, so rebuilding does not cost you the permission.

### Releases

Push a tag and the [release workflow](.github/workflows/release.yml) builds a universal app, signs it, publishes the release and updates the Homebrew cask.

```bash
git tag v1.1.0 && git push origin v1.1.0
```

Signing secrets, in order of preference:

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64`, `DEVELOPER_ID_P12_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD` | A Developer ID certificate and notarization credentials. The app opens without any warning. |
| `NBAR_SIGNING_P12_BASE64`, `NBAR_SIGNING_P12_PASSWORD` | The certificate from `scripts/setup-signing.sh --export`. Permission survives updates; the first launch needs **Open Anyway**. |

Without either, builds are ad-hoc signed.

### Project layout

```text
Sources/NBar/
  main.swift                      App entry point and NBar's status item
  PanelController.swift           The drop-down panel and keyboard handling
  ContentView.swift               Panel interface
  SettingsWindow.swift            Settings window
  OnboardingWindow.swift          First-run guide
  AppModel.swift                  List state, groups, actions
  Preferences.swift               Settings storage
  AccessibilityService.swift      Reading and pressing menu bar items
  MenuBarSnapshot.swift           One display's menu bar layout
  MenuBarDisplay.swift            Displays and their status areas
  MenuBarHider.swift              Collapsing the original icons
  MenuBarArranger.swift           Moving icons and NBar itself
  OverflowShield.swift            NBar's mark over «
  OverflowClickInterceptor.swift  Routing clicks on « to NBar
  BrandMark.swift                 The logo, drawn in code
  Diagnostics.swift               Copy Diagnostics
Tests/Checks/                     Logic checks run by `make check`
Tests/E2E/                        End-to-end checks run by `make e2e`
scripts/                          Build, signing, install and packaging
Casks/                            Homebrew cask
```

## Contributing

Issues and pull requests are welcome. Run `make check` before sending a change, and `make e2e` for anything that touches the menu bar. Bug reports are easiest to act on with the output of **Settings → About → Copy Diagnostics**.

## License

[MIT](LICENSE)

<p align="center"><sub>NBar, 牛吧. Made for people who run too many menu bar apps.</sub></p>
