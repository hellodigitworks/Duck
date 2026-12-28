# Changelog

Every release of Duck, newest first.

## [1.3.0] - 2026-12-28
### Added
- Duck's mark turns orange when there is an update. Right-click it to install, or leave it and Duck installs by itself while you are away.
- With Update automatically off, Duck still looks for a new version and turns orange, but downloads and installs nothing until you ask.

### Fixed
- The hint under Duck's mark no longer gets stuck on screen, over the window below. It shows when you rest the pointer on the mark and closes when you move away or click.

## [1.2.0] - 2026-12-26
### Added
- Duck updates itself. A new version arrives within hours and installs while you are away from the Mac. Untick Update automatically in the window to turn that off.
- Report a problem, on the site under the download button. If the page breaks by itself, hdw is told.

### Changed
- The picture that shows when a link is shared is new: the name alone, in the middle, so no chat app cuts it.
- Duck has its own look again, in the window and on the site: Exposure for the name, Inter for the rest.

## [1.1.4] - 2026-12-15
### Fixed
- On a monitor, icons you dragged just left of the line no longer end up in the middle of the menu bar when Duck hides them. They go out of sight, as they do on the MacBook.

## [1.1.3] - 2026-12-13
### Changed
- The line now stands just left of Duck's mark. Every icon left of the line hides, every icon between the line and the mark stays. Hold ⌘ and drag an icon across the line to choose, and it stays where you put it.
- Duck waits while you are using the menu bar. With a menu or panel open from any icon, the icons stay out until you close it, then hide two seconds later.
### Fixed
- Duck no longer moves its mark or your icons around on its own. Icons you drag out stay out, icons you drag in stay in.
- Showing and hiding no longer swap icons between the two sides.
- Plugging a monitor in or taking it out keeps hidden icons hidden. Before, every icon came back out for a few seconds and slid away again.
- A second screen of a different size no longer lets icons show through when you click over to it.
- A click on the mark while the menu bar is still settling is kept, not dropped.

## [1.1.2] - 2026-10-04
### Fixed
- Duck's mark stays where you put it. Restarting the Mac, waking it from sleep, or plugging a monitor in or out no longer moves it to another place in the menu bar.
- Icons you want to keep showing no longer end up on the hiding side after a monitor change, and icons no longer get stuck next to the mark where they cannot hide.
- Duck waits for the menu bar to finish loading at login instead of giving up and starting from a default spot.

## [1.1.1] - 2026-09-25
### Fixed
- Duck's icon follows the Mac's look on macOS 26 and later: a cream tile with an ink duck in light mode, an ink tile with a cream duck in dark, and the clear and tinted styles too. Before, macOS darkened the icon on its own and the duck all but disappeared into it.

## [1.1.0] - 2026-09-25
### Added
- Duck is signed with hdw's Apple Developer ID and notarised by Apple. It opens straight away, with no warning and no trip to Privacy & Security.
- Duck now comes as a disk image. Open it and drag Duck into Applications.
- Duck updates itself. It looks for a newer release once a day, says so only when there is one, and downloads, checks and installs it once you agree. Choose Check for Updates from its menu to look right away.
- Look for updates daily, in Preferences, with Check now under it. Turn the daily look off and Duck only ever looks when you ask.

## [1.0.1] - 2026-09-12
### Fixed
- Duck now honours the chosen auto-hide delay after login. It no longer hides Wi-Fi, battery, and other menu bar controls immediately while macOS is still starting them.
- Duck retries auto-hide for up to 30 seconds when a temporary system control, such as the brightness slider, has the menu bar moving. It closes after the control is finished instead of staying open.

## [1.0.0] - 2026-09-09
### Added
- Duck hides the menu bar icons you are not using right now. Drag an icon to the left of Duck's mark, click the mark, and it is out of sight. Click again and it is back.
- Nothing is removed. The icons are out of view, not gone.
- Five marks to pick from: plus, chevron, dot, line, corner. Each shows one shape while the icons are hidden and another while they are showing.
- Hide again automatically, after a delay you choose.
- Start at login.
- Show in Dock, off by default.
- A Homebrew list of its own: `brew install --cask hellodigitworks/duck/duck`.
- What changed, in the window: the version in the foot opens the notes.
- An update check that says when a newer Duck is out, and never downloads anything by itself.
