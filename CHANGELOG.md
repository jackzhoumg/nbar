# Changelog

## 1.1.0

A redesign around two groups, and a lot of work on stability.

- **Two groups.** The panel lists icons collapsed into NBar and icons kept in the menu bar. Drag a row between them, or use its ⋯ menu, and NBar moves the real icon for you.
- **Place it for me.** NBar moves its own icon next to the input source, so new users never need to ⌘-drag. If NBar starts out inside «, one click on « is enough.
- **Right click.** Right-clicking a row opens the menu the app shows on a right click.
- **Multiple displays.** By default NBar collapses icons on the display with the notch. On other displays its item becomes a capsule with NBar's mark and the number of collapsed icons, instead of blank space. Following the mouse is a setting.
- **Steadier collapsing.** NBar waits for the menu bar to settle before it resizes, never grows past the space beside the notch, and refuses to keep an icon in the menu bar when that would push NBar itself into «.
- **Menus open where you are.** An icon kept in the menu bar is clicked where it is drawn.
- **Settings window** with General, Menu Bar and About tabs, including permission status and Copy Diagnostics.
- **First-run guide** for permission, placement and the basics.
- **Permission survives updates.** Builds are signed with a stable certificate instead of an ad-hoc signature.
- End-to-end tests that drive the real menu bar (`make e2e`), plus a 30-minute soak test.

## 1.0.0

The first public release.

- Every third-party menu bar icon in one searchable, scrollable column.
- Click an item to open its own menu in place. It goes back into NBar when the menu closes.
- On macOS 27, collapses the original icons and takes over the system « button.
- Battery, Wi‑Fi, clock, Control Center and other system items stay where they are.
- Keyboard first: type to search, ↑↓ to choose, ↩ to open, Esc to close.
- Pin favorites to the top. Optional launch at login.
- Liquid Glass panel on macOS 26 and later.
- Universal binary for Apple silicon and Intel.
