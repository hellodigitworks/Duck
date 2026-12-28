# Duck

![Duck](docs/images/hero.png)

Hides the menu bar icons you are not using right now. Drag them to the left of Duck's
mark, click it, and they are out of sight. Click again and they are back. Nothing is
removed and nothing is running except one small menu bar app.

**[duck.hellodigitworks.com](https://duck.hellodigitworks.com/)** · [Download](https://github.com/hellodigitworks/Duck/releases/latest/download/Duck.dmg)

One mark and nothing else: a plus while the icons are hidden, an ✕ while they are
showing. It rotates between the two. No line, no gap, nothing else in the bar. Four other
looks in Preferences if the plus is not yours: chevron, dot, line, corner.

## How it hides

![A crowded menu bar, then the same bar with Duck](docs/images/menubar.png)

macOS lays out menu bar icons from the right, and an icon that does not fit drops off the
left end. The line is an item too: it drops its picture and widens, with a few empty items
beside it, until the bar is full, which takes every icon left of it out of view. Narrow them again and the icons come
straight back.

Three details, all measured on macOS 27:

- **The width has to go up in steps.** Set it in one jump and macOS shuffles the icons
  sideways and keeps them on screen: a gap where the icons were, nothing hidden. So the
  first hide on a screen walks the width up, then Duck remembers what worked and opens
  there next time. That is why the icons only slide across the bar once.
- **One item can only take about half the screen.** Past that macOS ignores it, so the
  width is shared across several items instead of piled onto one.
- **An empty status item is 16pt wide, not nothing.** A width constraint on its content
  view holds it open, and that was the gap in the bar. Dropping the constraint and setting
  the window size by hand takes the item down to a single point. The trick comes from
  [Ice](https://github.com/jordanbaird/Ice); its own note is that a future macOS could take
  it away, so if the constraint is missing the items simply rest at 16pt as they used to.

## Get it

Download [`Duck.dmg`](https://github.com/hellodigitworks/Duck/releases/latest/download/Duck.dmg),
open it, and drag Duck into Applications. Open it from there. Its mark appears in the
menu bar.

Duck is signed with hdw's Apple Developer ID and notarised by Apple, which means Apple
has checked it and macOS opens it with no warning.

Needs macOS 13 or later on Apple silicon. Built and tested on macOS 27, older versions are
untested.

## Use it

Duck's mark appears in the menu bar, and the first time its window comes with it.

- While the icons are showing, a thin line stands just left of the mark. Every icon left of
  that line hides. Every icon between the line and the mark, or right of the mark, stays.
- Hold ⌘ and drag an icon across the line to choose: left of it hides, right of it stays.
  Duck never moves it back.
- Click the mark to hide or show them. `+` means hidden, `✕` means showing.
- The very first time nothing hides until you click ✕. After that Duck starts hidden.
- They hide again on their own after 10 seconds. Change or switch that off in Preferences.
- Right-click the mark for the menu: show, hide, Preferences, Quit. Hold ⌥ and
  Preferences becomes Copy Diagnostics.

**Start at login.** A checkbox in Preferences. Move the app to `/Applications` first so
macOS can always find it.

**Show in Dock.** Off by default: Duck lives in the menu bar and nowhere else. Tick it and
Duck also gets an icon in the Dock and a place in ⌘-Tab, the moment you tick it.

**Hide the app control badge.** Off by default, on macOS 27.3 and later. macOS shows a badge while an
app controls the Mac (System & App Protection Override, once called Accessibility). Switch this on and
Duck hides it, and the small icon macOS puts in its place. macOS asks once for access to the two settings
files that hold them. **For apps I know** covers the apps in use when it was switched on: a new one still
shows its badge, and Duck's menu can hide that one too. **For every app** hides them all. Switch it off
before deleting Duck, which puts macOS's own settings back.

**Updates.** Duck keeps itself up to date. It looks for a newer release every four hours,
downloads it, checks the signature, and swaps itself over once the Mac has been left alone
for two minutes. Untick Update automatically and it still looks, but installs nothing until
you say so. Choose Check for Updates from its menu to look right away. While there is an
update the mark is orange, and the menu installs it. Every release is signed
with a key held on one Mac, so a file swapped anywhere along the way is refused. The
downloading and installing is [Sparkle](https://sparkle-project.org), the library most Mac
apps outside the App Store use for this.

**If something goes wrong.** Right-click the mark, hold ⌥, and choose Copy Diagnostics: the Mac,
the screens, every item's position and the recent log land on the clipboard, ready to
paste into an issue. The log itself is at `~/Library/Logs/Duck.log`.

**From a script, Raycast or Shortcuts:**

```bash
/Applications/Duck.app/Contents/MacOS/Duck --toggle
```

## Rebuild from source

```bash
zsh scripts/make-app.sh
```

The app is assembled outside the project folder and the script prints where it landed.
Google Drive tags everything it syncs, and one tagged file anywhere inside a bundle makes
its signature fail to verify, which is enough to stop an update installing. Add `--install`
to copy the finished app into `/Applications`, or `--release` to have Apple notarise it
and write `build/Duck.dmg` and `build/Duck.zip`, the two files a GitHub release carries.

Builds are signed with hdw's Developer ID when its certificate is in the keychain, and
ad-hoc otherwise. Notarising needs the Apple login saved once on this Mac under the name
duck-notary:

```bash
xcrun notarytool store-credentials duck-notary --key <AuthKey file> --key-id <key ID> --issuer <issuer ID>
```

The key is an App Store Connect team key with Developer access, the same one FieldCut
notarises with. Its file, key ID and issuer ID are listed in `~/.fieldcut/apple.env`.
The command copies the key into the keychain, never into the project.

Tests:

```bash
zsh scripts/test.sh
```

The pictures above, the social card, the landing page's icons and the shot for hdw lab all
come from one script, so none of them is ever edited by hand:

```bash
zsh scripts/make-images.sh
```

Inter is built from its open-licence source by
`scripts/make-fonts.py`: small static files for the app, woff2 for the page. Exposure (205TF)
is a licensed face and is copied in as it is: `fonts/ExposureTrial-30.otf` for the app,
`site/fonts/exposure-30.otf` for the page. hdw has permission to ship it.

## The landing page

`site/` is duck.hellodigitworks.com: one page, no build step, its own Cloudflare Pages
project. The project kept its first name, tuck, when the app became Duck; only the address
changed, and the old one sends people on. Deploy from the top folder, the one holding
`wrangler.toml`, so the server functions in `functions/` go up with the page:

```bash
npx wrangler pages deploy site --project-name tuck --branch main
```

`wrangler.toml`, `functions/` and `migrations/` sit beside `site/` on purpose. Anything
inside `site/` is public.

## Stats

`admin/stats.html` shows how many Macs ran Duck each day, downloads per day, the version
split and countries. Open it from the Mac by double-click. It is never deployed: `admin/`
sits outside `site/`, which is the only folder that goes live.

Duck itself sends nothing new. The site counts the update checks every copy already
makes (`functions/appcast.xml.js`) and saves GitHub's download totals once a day.
Each Mac is a hash of its network address with a salt that is deleted the next day, so
no address is kept and no Mac can be followed across days. The numbers live in a free
Cloudflare D1 database called duck-stats, made by `scripts/make-stats-db.sh`.

The page reads them from `/api/stats` on the site, which only answers with the right key.
`zsh scripts/make-stats-key.sh` makes one, writes it into `admin/key.local.js` and gives
the same key to the site. That file is gitignored: never commit, deploy or share it. The
site picks up a new key on its next deploy.

## Folders

| Folder | What |
|---|---|
| `src/data/` | Settings, start at login, the log. No screen code |
| `src/app/` | App start-up and the menu bar items |
| `src/badge/` | Hiding the app control badge. `disbar/` is from [disbar](https://github.com/stuible/disbar), MIT licence |
| `src/ui/` | The mark artwork and the preferences window |
| `scripts/` | Build script, test script, icon generator and image generator |
| `icons/` | The duck in `duck.svg`, and the app icon made from it |
| `fonts/` | Exposure and Inter, the two faces the app ships. Inter is generated, Exposure is licensed |
| `site/` | The landing page, the update feed and the stats API, deployed as they are |
| `admin/` | The local stats page. Never deployed |
| `tests/` | Checks for the settings, the mark and the release notes |
| `docs/images/` | The pictures in this README, the social card and the lab shot. Generated |
| `build/` | The release DMG and zip (generated, not committed). The app itself is built outside the project |

## Releases

The version lives in one place: the `VERSION` file at the project root. Everything else reads it from there,
so it is never typed twice.

| Change | Bump | Example |
|---|---|---|
| A fix | patch | 1.0.0 → 1.0.1 |
| A new feature | minor | 1.0.0 → 1.1.0 |
| A breaking change, or a full redesign | major | 1.0.0 → 2.0.0 |

Bump on finished work, never on every edit. Every bump gets an entry in
`CHANGELOG.md`, newest at the top.

Write notes the way Wispr Flow, Claude and Raycast do. One short line each, about ten words at most,
saying what someone can do now or what got fixed: "Open several folders as one shoot." "Updated share image."
No reasons, no how it works, no font names, nothing about hdw. If nobody would notice the change, write
"Bug fixes and improvements." and stop there.

`scripts/make-app.sh` reads it into the app's Info.plist. `CHANGELOG.md` is copied into the
bundle, so the What's new panel in the window reads the same file the release was
cut from.

Cutting one, in order:

1. Bump `VERSION` and write the entry in `CHANGELOG.md`.
2. `zsh scripts/make-app.sh --release` builds the app, has Apple notarise it, and writes
   `build/Duck.dmg` and `build/Duck.zip`. It waits on Apple for a minute or two each.
3. Attach both files to a GitHub release tagged `v<version>`.
4. `zsh scripts/make-appcast.sh` signs the zip and writes `site/appcast.xml`, the feed
   Duck reads. The notes in it come straight out of `CHANGELOG.md`.
5. Deploy `site/`. Until that lands, nobody is offered the release.

The key that signs step 4 is in this Mac's keychain and nowhere else, so a release can only
be cut here. Its public half sits in `scripts/make-app.sh` and goes into every build, which
is how a copy of Duck knows the download it just fetched is really ours. Sign the zip after
