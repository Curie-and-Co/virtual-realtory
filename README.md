# Home Scan

An iPhone app that lets someone scan their own home. The scan is one file that our 3D tour tools turn into a finished render.

## What it does

1. **Starts scanning right away.** The person gives the home a name, then scans one room after another. There are two ways,
   and the app picks by phone:
   - **iPhone Pro (LiDAR):** walk around and Apple's RoomPlan finds walls, doors, windows and furniture.
   - **Other iPhones:** point at each corner of the floor, the ceiling, then the doors and windows. This does not find furniture.
2. **Guesses what each room is**, from RoomPlan's own label or the furniture in it (`RoomShape.guess`). Tap a room on the floor
   plan to correct its type or name.
3. **Asks about every door that leads to no scanned room.** Each one is scanned or knowingly left closed before the scan can be
   sent, so no room goes missing by accident (`HomeScan.uncheckedDoors`).
4. **Takes photos by itself.** It saves sharp pictures from new angles, with the exact place and direction of the camera, and
   points out walls that no photo shows.
5. **Packs everything** into one `.homescan.zip`, described in [docs/scan-format.md](docs/scan-format.md).

## Folders

| Folder | What is in it |
| --- | --- |
| `ScanKit` | The scan format and all the geometry. Plain Swift, tested without a phone. |
| `App` | The iPhone app (iOS 17 and later). |
| `Samples/garden-flat` | A made-up scan for tests and for trying the render tools. |

## Running it

You need a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen --spec App/project.yml
open App/HomeScan.xcodeproj
```

Pick your team under Signing & Capabilities, plug in an iPhone and press Run. Scanning needs a real phone. In the simulator, add
the launch argument `-sample` to look around a scanned home, and `-open-doors` as well to try the door check.

Tests for the geometry: `swift test --package-path ScanKit`. Each pull request also builds the app for a real iPhone and
walks through its screens on a simulated one.

## Good to know

- **All rooms share one coordinate space**, which is why they line up. It lasts while ARKit's session runs. After an interruption
  the app asks the person to go back to a room it knows (`ScanSession.swift`).
- **RoomPlan's view must never leave the screen while a home is open.** Since iOS 17.4 that resets the AR session's place, and
  the next room lands on top of the last one. `RoomScanner` keeps one view for the whole home, behind the other screens. This is
  also why scanning is not a full-screen cover.
- **A lost place is caught three ways:** while walking (`PlaceWatch`), when a room is started from inside another one, and when a
  finished room covers another. `tracking.json` in a sent scan shows what happened.
- **RoomPlan has limits.** Apple advises rooms up to about 30 × 30 ft, five minutes a scan, and about 2,000 sq ft in total. Developers
  report `exceedSceneSizeLimit` errors after ten or so rooms.
- **Scans show the inside of people's homes.** Never commit one here. `.gitignore` blocks the usual names.
