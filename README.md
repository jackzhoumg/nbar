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

**NBar turns the menu bar sideways.** Every third-party icon lives in one clean, searchable column that drops down from the menu bar. Pick one, and its own menu opens right where you are. Close the menu and it goes back into NBar. No row, no notch, no limit.

## Highlights

- **A column, not a row.** Ten icons or fifty, the list scrolls. Width and the notch stop mattering.
- **The real menu, in place.** NBar presses the original item through macOS Accessibility, so you get the app's own menu. It is not a launcher.
- **Look, then put it back.** Open an item, use it, close it. It stays collapsed the whole time.
- **Takes over «.** On macOS 27, NBar collapses the original icons into the system overflow and puts its own mark on the « button. One click shows NBar's list instead of spreading everything across the bar.
- **Leaves the system alone.** Battery, Wi‑Fi, clock, Control Center, input sources, Siri and Spotlight stay exactly where Apple put them.
- **Keyboard first.** Click the icon and type. ↑↓ to choose, ↩ to open, Esc to close.
- **Pins.** Keep the icons you reach for most at the top.
- **Feels like macOS.** Liquid Glass on macOS 26 and later, system accent color, light and dark mode, VoiceOver labels.
- **Small and private.** Native Swift and AppKit, universal binary, no dependencies, no network access, no analytics.

## Install

### Homebrew

```bash
brew tap jackzhoumg/nbar https://github.com/jackzhoumg/nbar
brew install --cask nbar
```

### Download

Grab `NBar-<version>.dmg` from the [latest release](https://github.com/jackzhoumg/nbar/releases/latest) and drag NBar into Applications. Every commit to `main` also refreshes a [nightly build](https://github.com/jackzhoumg/nbar/releases/tag/nightly).

> [!NOTE]
> Releases are notarized once the project's Developer ID secrets are configured. Until then, macOS asks you to confirm the first launch: open **System Settings → Privacy & Security** and click **Open Anyway**.

### Build from source

Requires the Xcode Command Line Tools.

```bash
git clone https://github.com/jackzhoumg/nbar.git
cd nbar
make install
```

## Getting started

1. Launch NBar. It opens a short setup guide.
2. Click **Open Accessibility Settings** and switch NBar on. NBar picks it up by itself.
3. Hold ⌘ and drag NBar's icon in the menu bar to where you want it, for example just left of the input source. Icons to its left collapse into NBar.

Click NBar's mark, where « used to be, to open the list. Right-click it for settings.

## How it works

NBar uses only public macOS APIs.

| Step | What NBar does |
| --- | --- |
| Find | Reads each app's status items through the Accessibility attribute `AXExtrasMenuBar`. |
| Open | Performs `AXPress` on the chosen item. Its menu opens in place, even while the icon is collapsed. |
| Collapse | Widens NBar's own status item to fill the space between the notch and NBar. macOS 27 moves the icons that no longer fit into its overflow. NBar steps the width down if it overshoots. |
| Take over « | Draws NBar's mark over the overflow button and catches clicks on it with an event tap, so clicking it opens NBar. |

NBar controls other apps' interface elements, so it cannot run in the App Sandbox and cannot be sold on the Mac App Store. Ice, Bartender and other menu bar managers are distributed outside the App Store for the same reason.

## Compatibility

| | macOS 14–26 | macOS 27 |
| --- | :---: | :---: |
| Column of every icon, with search and pins | ✓ | ✓ |
| Open an icon's menu, even under the notch | ✓ | ✓ |
| Collapse the original icons | | ✓ |
| Take over the « button | | ✓ |

Tested on a 14-inch MacBook Pro with macOS 27.

## Privacy

NBar reads the titles and positions of menu bar items so it can list and open them. Everything stays on your Mac. NBar makes no network requests and stores only your preferences: pinned items, the collapse setting and launch at login.

## Development

```bash
make check    # logic checks
make app      # build build/NBar.app for this Mac
make install  # build, install to ~/Applications and launch
make dmg      # universal build, packaged as build/NBar-<version>.dmg and .zip
```

macOS ties the Accessibility permission to an app's code signature. Local builds are ad-hoc signed, so each rebuild needs the permission switched on again. To keep it across rebuilds, sign with a stable certificate. A free Apple ID in Xcode provides one:

```bash
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" make install
```

### Releases

Push a tag and the [release workflow](.github/workflows/release.yml) does the rest. It builds a universal app, signs and notarizes it if the secrets below are set, publishes the release, and updates the Homebrew cask.

```bash
git tag v1.0.0 && git push origin v1.0.0
```

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Developer ID Application certificate exported as `.p12`, base64-encoded |
| `DEVELOPER_ID_P12_PASSWORD` | Password of that `.p12` |
| `APPLE_ID` | Apple ID used for notarization |
| `APPLE_TEAM_ID` | Your team ID |
| `APPLE_APP_PASSWORD` | An app-specific password for that Apple ID |

### Project layout

```text
Sources/NBar/
  main.swift                      App entry point and NBar's status item
  PanelController.swift           The drop-down panel and keyboard handling
  ContentView.swift               Panel interface
  AppModel.swift                  List state, pins, launch at login
  AccessibilityService.swift      Reading and pressing menu bar items
  MenuBarHider.swift              Collapsing the original icons
  OverflowShield.swift            NBar's mark over «
  OverflowClickInterceptor.swift  Routing clicks on « to NBar
  BrandMark.swift                 The logo, drawn in code
Tests/Checks/                     Logic checks run by `make check`
scripts/                          Build, install and packaging
Casks/                            Homebrew cask
```

## Known limitations

- The list shows each app's icon, not its live menu bar glyph, such as a network speed or CPU reading.
- Some apps expose no readable title for their item. NBar shows the app name.
- A few apps ignore Accessibility presses. NBar opens the app instead.
- Collapsing depends on how macOS 27 lays out the menu bar and may need adjusting for future versions.

## Contributing

Issues and pull requests are welcome. Run `make check` before sending a change, and include the macOS version and Mac model in bug reports about menu bar layout.

## License

[MIT](LICENSE)

<p align="center"><sub>NBar, 牛吧. Made for people who run too many menu bar apps.</sub></p>
