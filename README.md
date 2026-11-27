<p align="center"><img src="Icon/AppIcon.svg" width="160" alt="Mission Finder icon"></p>

# Endless Sky Mission Finder

A native macOS app for [Endless Sky](https://github.com/endless-sky/endless-sky) players. It reads your
save and the game's own data files, and lists every mission, short scene, random encounter and message
buoy you can now get but have never been offered: the content you've missed as the game has grown.

It's **spoiler-free by default**: you see where to go, which faction, how it's offered and the odds,
not the mission's name or story. Names can be revealed one at a time, or all at once from the toolbar.

> Not affiliated with the Endless Sky project. It only reads your files; it never changes the game or your saves.

## Download

Grab the latest `MissionFinder-<version>-macOS.zip` from **Releases**, unzip it and move
*Mission Finder.app* to Applications. Requires macOS 14 Sonoma or later; runs natively on Apple silicon and Intel.

The app is ad-hoc signed, not notarised, so the first time macOS will block it. Either right-click the
app ▸ **Open** ▸ **Open**, or run:

```sh
xattr -dr com.apple.quarantine "/Applications/Mission Finder.app"
```

Each push to `main` also produces a test build, attached to the run under **Actions**.

## Using it

On launch it finds the installed game and opens your most recently played pilot.

- **Sidebar**: filter by availability (guaranteed, chance-based, conditional, blocked by fleet), type
  (mission, short scene, random encounter, ship encounter, message buoy), faction, threads vs one-offs,
  repeatable entries, ones you've ticked as done, and places you've never landed.
- **Table**: sort by any column; tick **Done** as you play (kept per pilot).
- **Details** (toggle with the toolbar's Details button): every planet or system where it can
  happen, with the ones you've never visited marked, and how many visits give a 90% chance of seeing a
  chance-based entry.
- **File ▸ Open Save…** (⌘O) to switch pilots, **Choose Game Data…** (⇧⌘O) to point at another copy of the
  game or a `data` folder from a GitHub checkout, **Export CSV…** (⌘E).

## What it reads

| | Where |
|---|---|
| Game data | `Endless Sky.app/Contents/Resources/data`, looking in `/Applications`, `~/Applications` and the Steam library |
| Plugins | the `data` folders of plugins your save lists as active, from `~/Library/Application Support/endless-sky/plugins` and the game bundle |
| Saves | `~/Library/Application Support/endless-sky/saves` (the game's `~~previous` backups are skipped) |

Because it reads the copy of the game you have installed, results always match the version you play.

## How it decides what's available

It re-implements the parts of the game that decide whether a mission is offered:

- the mission's `to offer` and `to fail` conditions, evaluated against your save's conditions, licences,
  reputations, visited systems and planets, credits, date and fleet;
- the `source` location filter (planet, system, government, attributes, `near`, `not`, `neighbor`,
  `visited`), against the galaxy *after* the events recorded in your save;
- where it's offered (spaceport missions need a spaceport; job-board jobs are excluded);
- anything already offered once (accepted, declined, failed or done) is excluded, as are silent
  background triggers that show the player nothing.

| Available | Meaning |
|---|---|
| Yes | Offered next time you're there |
| N% chance | The game rolls `random` (0–99) on each check; N is the share of rolls that pass |
| Depends on … | Needs something a save can't settle, such as where you arrive from |
| Not with your current fleet | Only your fleet's firepower, cargo appeal or capacity is in the way |

Fleet firepower and cargo appeal use the game's own formulas (`Ship::CalculateDeterrence` and
`Ship::CalculateAttraction`) applied to the weapons and cargo space of your unparked ships.

**Threads.** An entry is part of a thread if another mission needs it, or it needs a specific earlier
mission. Conditions that many missions share (a licence, first contact with a species) count as broad
gates rather than thread links, and negative checks are ignored. Short scenes that only need story
progress are marked *One-off (unlocked by story)*.

### Known limits

- Named "person" ships, radio hails and random NPC spawns aren't recorded in saves, so they can't be tracked.
- Outfitter stock in `source` filters and relative heat damage in the firepower formula aren't modelled.
- `gamerule:`, `global:`, `person destroyed:` and a few other rare conditions count as unknown, shown as
  "Depends on something not in the save".
- Distances use hyperlanes only, as the game does by default.

## Building from source

Needs Xcode 15 or later (Swift 5.9+).

```sh
git clone <this repo> && cd <repo>
open Package.swift            # Xcode: pick the MissionFinder scheme and My Mac, then Run
scripts/build-app.sh          # or build "build/Mission Finder.app" and a zip from the command line
                              # (the icon needs rsvg-convert: brew install librsvg)
swift test                    # engine tests (also run on Linux)
```

There's also a command-line tool using the same engine:

```sh
swift run es-missions                     # installed game + most recent save
swift run es-missions --json > out.json
swift run es-missions --data /path/to/endless-sky/data --save /path/to/pilot.txt --names
```

The engine (`Sources/ESCore`) has no UI dependencies and builds on Linux, so the CLI works there too.

## Releases and CI

`.github/workflows/build.yml` runs on every push, pull request and tag:

- **Linux**: builds the engine and CLI and runs the tests (`swift:6.0` container).
- **macOS**: runs the tests, builds a universal app and CLI, and uploads both zips as a build artifact.
- **Tags `v*`**: also publishes a GitHub Release with the zips and generated notes.

To release: `git tag v1.0.0 && git push origin v1.0.0`. The workflow creates the release, or attaches
the zips to it if you've already created it by hand.

## Project layout

```
Package.swift
Sources/ESCore/          parser, game data, save, conditions, location filters, threads, analyzer
Sources/es-missions/     command-line tool
Sources/MissionFinder/   SwiftUI app
Tests/ESCoreTests/       engine tests with a small synthetic galaxy
Icon/                    AppIcon.svg and make_icon.py, which renders the .icns
scripts/build-app.sh     builds the .app bundle and zips
```

## Licence

GPL-3.0, the same licence as Endless Sky, whose mission logic this re-implements. See `LICENSE`.
