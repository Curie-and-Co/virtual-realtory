# The scan file, version 1

A scan is a zip named `<home>.homescan.zip`. It holds one folder:

| File | What it is |
| --- | --- |
| `scan.json` | Everything that was measured. Start here. |
| `photos/<id>.jpg` | Photos, as the camera sensor sees them (landscape). |
| `photos/<id>-depth.png` | Distance for each pixel in millimetres, 16-bit. Same view as the photo, smaller. LiDAR phones only. |
| `roomplan/<id>.json` | Apple's own record of a room (`CapturedRoom`), kept so it can be processed again. LiDAR phones only. |
| `world.arworldmap` | ARKit's memory of the home. |
| `tracking.json` | Where the phone was about once a second and whether it knew its place (`state`), for finding out why a plan went wrong. May be missing. |

## Space

Metres, with z up and x to the right on the plan, as in Blender. The origin is wherever the first scan started, so floors are
usually near -1.4. All rooms, photos and furniture in a scan share this space.

If the phone lost its place between two rooms, each room is still right in itself but they may lie on top of each other. The app
warns about this, but the person can keep such a scan, so check before you trust how rooms connect.

## scan.json

- `format` is `home-scan` and `version` is `1`. Refuse a version you do not know.
- `rooms` lists every room of the home. `status` is `scanned` or `closed` (show a shut door with the room's name). A sent scan
  has no `waiting` rooms.
- `photos` lists photos and the `room` each belongs to.
- Optional values are left out, not null.

### A room's `shape`

| Field | Meaning |
| --- | --- |
| `method` | `lidar` or `corners`. Corner scans have no furniture and are less exact. |
| `story` | 0 for the lowest scanned floor. |
| `outline` | Corners `[x, y]`, anticlockwise from above. Wall n runs from corner n to n + 1. |
| `floor`, `ceiling` | Heights. |
| `openings` | `door`, `window` or `opening` (a doorway without a door). `wall` is the wall's number. `start` and `end` lie exactly on it, apart from each other and from its ends. `closed` is `true` on a door that leads to no scanned room and stays shut. |
| `labels` | What RoomPlan takes the room for, such as `bedroom`. May be missing. The room's `kind` is what the person settled on. |
| `objects` | Furniture as boxes. `center`, `size` (width, depth, height), and `turn` in degrees anticlockwise. At 0 the front faces -y. |

A door between two scanned rooms appears in both, once on each side of the wall.

### A photo

`lens` is fx, fy, cx, cy in pixels. `camera` is the camera-to-world matrix as 16 numbers, column by column. The camera looks along its
own -z with y up, so in Blender it can be used directly as a camera's `matrix_world`.

## Kept open for redecorating

Projectors and an AR app both need to put a picture on an exact wall. A wall is named by its room's `id` and its number, and its
size and place follow from `outline`, `floor` and `ceiling`. An AR app can load `world.arworldmap` in the same home to find that same wall
again. Scanning a room again can change its wall numbers.
