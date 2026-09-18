# GUTest — CampusAdmin: How Mapping & Data Storage Works

This report covers **only the CampusAdmin target** (and the `Shared/` code it depends on)
in the GUTest Xcode project. It is meant to be handed to another Claude conversation as
background before asking "how does CampusUser consume this zone data."

Source files referenced:
- `CampusAdmin/AR/AdminARManager.swift` — the brain of the admin app
- `CampusAdmin/Views/AdminMapperView.swift` — main AR screen + control panel
- `CampusAdmin/Views/LinkZonesView.swift` — cross-zone edge editor
- `CampusAdmin/Views/TourPathEditorView.swift` — tour stop ordering UI
- `Shared/AR/ARSessionManager.swift` — ARKit session, world map I/O, drift correction math
- `Shared/AR/PathRenderer.swift` — draws AR line segments (edges/path/tour preview)
- `Shared/Models/{CampusGraph,Waypoint,Edge,Zone,TourPath}.swift` — Codable data model
- `Shared/Navigation/{Dijkstra,GraphValidator}.swift`
- `Shared/Components/WaypointMarkerComponent.swift`

---

## 1. High-level concept

CampusAdmin is a "mapping tool": an admin walks through a physical building/campus holding
a phone, and:

1. ARKit scans the floor and builds a persistent 3D map of the space (an `ARWorldMap`).
2. The admin taps the screen to drop **waypoints** (3D points with a type and label) at
   raycast-hit locations on the detected floor plane.
3. The admin connects pairs of waypoints with **edges** (a navigation graph, used later by
   Dijkstra in CampusUser).
4. The admin can record **reference images** (posters/markers on walls) — these are later
   used by CampusUser to relocalize and to correct for AR drift.
5. All of the above is scoped to a **zone** (e.g. "Floor 3", "Floor 4"). Multiple zones can
   be **linked together** with cross-zone edges so that navigation can span floors/buildings
   even though each zone has its own independent ARWorldMap/coordinate space.
6. Everything is serialized to JSON + a binary world map file per zone, and the whole
   `zones/` directory can be exported (as a folder) for the CampusUser app to import.

---

## 2. The AR session lifecycle (`ARSessionManager`, shared with CampusUser)

`AdminARManager` owns one `ARSessionManager` (composition, not subclassing — see
`AdminARManager.swift:84-110`). `ARSessionManager` owns the actual `ARView` (eagerly
created, never optional, `Shared/AR/ARSessionManager.swift:266-277`) and is the
`ARSessionDelegate`.

Key lifecycle:
- `setup()` is called once from `ARContainerView.makeUIView` after the view is in the
  hierarchy. It registers RealityKit components and defers `runSession()` to the next
  run-loop tick (starting an AR session against a zero-sized `CAMetalLayer` permanently
  breaks drawable allocation — there's an explicit comment about this).
- `runSession()`:
  - Removes all existing scene anchors (frees GPU memory).
  - Resets `correctionTransform` to identity, resets `isReady`/`isRelocalizing`/anchor
    caches.
  - On a background thread: loads `ARReferenceImage`s from the `ARReferenceImages`
    asset catalog group, and attempts to load a previously-saved `ARWorldMap` from
    `worldMapURL` (zone-specific, see §4).
  - Back on the main actor: builds an `ARWorldTrackingConfiguration` with
    `.horizontal` plane detection, `environmentTexturing = .automatic`, and (if a saved
    world map exists) sets `config.initialWorldMap = worldMap` and flips into
    **relocalizing** mode. If reference images were loaded, `config.detectionImages` is
    set so ARKit will recognize them as `ARImageAnchor`s.
  - `session.run(config, options: [.resetTracking, .removeExistingAnchors])`.
- Tracking-state callbacks (`ARSessionDelegate.session(_:didUpdate frame:)`) classify
  `frame.worldMappingStatus` into `MappingQuality` (`notAvailable` → `limited` →
  `extending` → `mapped`). World-map saving is only allowed once quality reaches
  `.mapped` (`canSaveWorldMap`).
- If relocalizing, the delegate waits for **20 consecutive stable frames** of
  `.normal` tracking before declaring `isReady = true` and firing `onRelocalized`.
  For a brand-new zone (no saved map), it instead waits for the very first
  `.normal` tracking frame and fires `onPlaneDetected`.
- All delegate callbacks extract primitive values (positions, matrices, strings) from
  the `ARFrame`/`ARAnchor` objects *before* hopping to the main actor, and heavy
  follow-up work (`onRelocalized` → `restoreMarkers()`) is deferred with
  `DispatchQueue.main.async` rather than run synchronously inside the delegate — both
  are deliberate workarounds for camera-freeze bugs (see comments in
  `ARSessionManager.swift:649-733`).

---

## 3. Two coordinate frames: "authored" vs "live", and the correction transform

This is the most important concept to carry into the CampusUser discussion.

- **Authored frame**: the coordinate space waypoints are *stored* in (i.e. what's in
  `campusGraph.json`). It's nominally the ARKit world coordinate space *at the moment
  the zone was originally mapped*.
- **Live frame**: ARKit's current session coordinate space *right now*. After a fresh
  `ARWorldMap` load, ARKit's relocalization is good but not perfect — repeated
  scanning sessions accumulate translation and yaw drift relative to the authored frame.
- `ARSessionManager.correctionTransform` (a `simd_float4x4`, identity by default) maps
  authored → live. `transform(_:)` applies it; `inverseTransform(_:)` applies its
  inverse (live → authored).
- **Why it matters for placement**: when the admin taps to place a new waypoint, the
  raycast hit is in the *live* frame, but it must be stored in the *authored* frame so
  all waypoints stay self-consistent. `AdminARManager.handlePlaceTap` therefore does
  `session.inverseTransform(worldPos)` before constructing the `Waypoint`
  (`AdminARManager.swift:153`). Rendering does the reverse: every marker/edge/path draw
  call re-applies `correctionTransform` to go authored → live
  (`ARSessionManager.placeWaypointMarker`, `PathRenderer.renderPath/renderEdges`).
- **How the correction transform itself is computed**: see §6 (Image Anchors). It is a
  *blended* SE(3) (rotation + translation) transform derived from currently-visible
  reference images compared against their recorded authored poses.

---

## 4. Zones: what they are and how they're stored on disk

A **Zone** (`Shared/Models/Zone.swift:8-18`) is just:
```swift
struct Zone: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var referenceImageNames: [String]   // images that "belong" to this zone
}
```

All zones + the cross-zone links between them live in a single **`ZoneManifest`**
(`Zone.swift:50-125`):
```swift
struct ZoneManifest: Codable {
    var zones: [Zone]
    var crossZoneEdges: [CrossZoneEdge]
}
```

### Disk layout (relative to the app's Documents directory)

```
Documents/
├── campusGraph.json          ← legacy flat-file path, used only when activeZoneID == nil
├── campus.worldmap           ← legacy flat-file path, ditto
└── zones/
    ├── manifest.json         ← ZoneManifest (all zones + crossZoneEdges)
    └── <zone-uuid>/
        ├── graph.json        ← that zone's CampusGraph (waypoints/edges/tourPath/imageAnchorRecords)
        └── map.worldmap      ← that zone's binary ARWorldMap (NSKeyedArchiver-archived)
```

This comes directly from `ARSessionManager.swift:308-334`:
```swift
var zonesDir: URL { docsDir.appendingPathComponent("zones") }
var manifestURL: URL { zonesDir.appendingPathComponent("manifest.json") }
var graphURL: URL {
    if let zoneID = activeZoneID {
        return zonesDir.appendingPathComponent(zoneID.uuidString).appendingPathComponent("graph.json")
    }
    return docsDir.appendingPathComponent("campusGraph.json")   // legacy fallback
}
var worldMapURL: URL {
    if let zoneID = activeZoneID {
        return zonesDir.appendingPathComponent(zoneID.uuidString).appendingPathComponent("map.worldmap")
    }
    return docsDir.appendingPathComponent("campus.worldmap")    // legacy fallback
}
```

So **every zone is a fully independent ARKit "world"** — its own ARWorldMap, its own
waypoint/edge graph, its own local coordinate origin. The only things that tie zones
together are the `ZoneManifest` (which zone owns which reference image names) and
`CrossZoneEdge` records (§8).

### Zone lifecycle in `AdminARManager`

- `createZone(name:)` — creates a `Zone`, appends it to `zoneManifest`, creates its
  directory on a background task, saves the manifest, then calls `switchZone(zone)`.
- `switchZone(zone:)` —
  1. Saves the *currently active* zone's graph to disk (so work isn't lost).
  2. Clears the AR scene (markers, edges, edge-selection state).
  3. Sets `currentZone`/`session.activeZoneID` to the new zone.
  4. On a background task: ensures the new zone's directory exists, loads its
     `graph.json` (or a fresh empty `CampusGraph()` if none exists yet), and checks
     whether a `map.worldmap` exists for it.
  5. Back on main: assigns `self.graph = loadedGraph`. **Only restarts the AR session
     if the zone already has a saved world map** (so empty zones don't trigger
     unnecessary, expensive session restarts — comment explicitly calls out GPU/camera
     resource exhaustion risk).
- `deleteZone(id:)` — removes the zone's directory in the background, removes it from
  the manifest (which also cascades to remove any `CrossZoneEdge`s touching that zone —
  `ZoneManifest.removeZone`), saves the manifest, and if the deleted zone was active,
  defers (one run-loop tick) switching to the first remaining zone, or fully resets to
  an empty state if none remain.
- `renameZone(id:to:)` — simple rename + manifest re-save.

---

## 5. Waypoints: placement, types, and what's actually stored

`Waypoint` (`Shared/Models/Waypoint.swift:14-73`):
```swift
struct Waypoint: Identifiable, Codable, Hashable {
    let id: UUID
    var type: WaypointType        // .location | .anchor | .gateway
    var label: String
    var description: String?
    var x, y, z: Double            // position in the AUTHORED frame, in meters
    var zoneID: UUID?
}
```

Three types, each with a distinct purpose:
| Type | Visible marker? | Labelled? | Purpose |
|---|---|---|---|
| `.location` | yes (blue sphere, r=0.05) | yes (billboard text) | A user-facing destination (room, desk, etc.) |
| `.anchor` | yes (orange sphere, r=0.03) | no | A hidden routing/path-shaping junction, not selectable as a destination |
| `.gateway` | yes (purple sphere, r=0.06) | yes | A boundary point used to connect to *another zone* (stairwell, elevator, door) |

(Marker creation: `ARSessionManager.placeWaypointMarker`, `ARSessionManager.swift:479-527`.)

### Placement flow (`AdminMode.place`)

1. User taps the screen while in **Place** mode. `AdminARManager.handleTap` requires
   `session.isReady` (floor detected / relocalized) first.
2. `session.raycastOnFloor(from: screenPoint)` raycasts against
   `.existingPlaneGeometry` with `.horizontal` alignment, returning a `SIMD3<Float>`
   world position in the *live* AR frame (`ARSessionManager.swift:541-556`).
3. `handlePlaceTap` auto-generates a label if the admin left the text field empty
   (`"Location N"`, `"Gateway N"`, `"AN"` for anchors), based on counts of existing
   waypoints of that type.
4. The live position is converted to the *authored* frame via
   `session.inverseTransform(worldPos)` (§3) before constructing the `Waypoint`.
5. `graph.addWaypoint(waypoint)` appends it to the in-memory `CampusGraph`.
6. `session.placeWaypointMarker(for: waypoint)` draws the sphere (+ optional billboard
   label) immediately, applying the *current* correction transform so it visually lands
   exactly where tapped.
7. `saveGraph()` is called — every single placement is persisted to disk immediately
   (atomically, on a background task — see §9).

### Removing / undoing

- `undoLastWaypoint()` removes the most recently added waypoint (`graph.waypoints.last`).
- `removeWaypoint(id:)` removes the waypoint plus any edges touching it
  (`CampusGraph.removeWaypoint`, `Models/CampusGraph.swift:158-162`) and any reference
  to it in the tour path, then calls `restoreMarkers()` to fully re-draw the scene from
  the graph (clears all marker entities and recreates them — simplest way to keep the
  3D scene in sync with the data model).
- Waypoints list / edges list / validation tab in `AdminMapperView`'s "Graph" sheet
  support per-row delete via swipe (`onDelete`).

---

## 6. Edges (the navigation graph) and validation

`Edge` (`Shared/Models/Edge.swift:8-39`):
```swift
struct Edge: Identifiable, Codable, Hashable {
    let id: UUID
    let fromID: UUID
    let toID: UUID
    var weight: Double   // Euclidean distance in meters, auto-computed
}
```

Edges are **undirected** in practice — `connects()`/`otherEnd()` check both directions,
and `CampusGraph.hasEdge(between:and:)` checks both orderings. Weight is always the
straight-line distance between the two waypoints' authored positions
(`Edge.init(from:to:)` calls `from.distance(to: to)`), recomputed automatically whenever
either endpoint's position changes (`CampusGraph.updateWaypoint`,
`Models/CampusGraph.swift:181-192`).

### Connect mode (`AdminMode.connect`)

1. First tap near an existing waypoint (`findNearestWaypoint`, max 0.5m, looking in the
   *authored* frame after inverse-transforming the tap) selects it as `edgeStartID` and
   highlights it with a translucent green sphere.
2. Second tap near a *different* waypoint creates the edge (rejects self-loops and
   duplicate edges), saves the graph, and re-renders all edges as green AR line
   segments via `PathRenderer.renderEdges`.
3. `cancelEdgeSelection()` clears the in-progress selection + highlight (also
   auto-triggered when switching mode away from Connect, `AdminMapperView.swift:152-156`).

### Validation (`GraphValidator`, shown in the "Validation" tab of the Graph sheet)

- `isFullyConnected` — BFS reachability from waypoint #0; true if every waypoint is
  reachable.
- `orphanedWaypoints` — waypoints with zero edges.
- `duplicateEdges` — pairs of edges connecting the same two waypoints (in either
  direction).
- `connectedComponents` — partitions all waypoints into reachability islands; the UI
  flags `componentCount > 1` as a problem (in orange).

This validation is purely informational in the Admin app (no enforcement) — it's there
to catch mapping mistakes (e.g. an isolated wing of waypoints) before exporting to
CampusUser, where an unreachable waypoint would simply fail Dijkstra.

---

## 7. Tour paths

`TourPath` (`Shared/Models/TourPath.swift`) is trivial:
```swift
struct TourPath: Codable, Hashable {
    var name: String
    var orderedWaypointIDs: [UUID]
}
```
It's an *ordered* subset of waypoint IDs, stored as part of the zone's `CampusGraph`
(`tourPath: TourPath?` field). `TourPathEditorView` lets the admin:
- rename the tour,
- add `.location` waypoints to the ordered list (`addTourStop`),
- reorder (`moveTourStop`, drag handles) and delete stops (`removeTourStops`),
- preview the full route in AR: `previewTourPath()` runs Dijkstra **between each
  consecutive pair of tour stops** (not just a straight line — it stitches together
  shortest sub-paths through the graph) and feeds the concatenated waypoint positions to
  `PathRenderer.renderPath` as a yellow line. Unreachable segments are counted and
  reported in the status bar rather than crashing the preview.

Every tour mutation calls `saveGraph()` immediately.

---

## 8. Cross-zone links (`LinkZonesView`, `CrossZoneEdge`)

Since each zone has its own independent ARKit coordinate space, you cannot directly
connect a waypoint in Zone A to a waypoint in Zone B by distance — there's no shared
frame. `CrossZoneEdge` (`Shared/Models/Zone.swift:20-48`) bridges this:

```swift
struct CrossZoneEdge: Identifiable, Codable, Hashable {
    let id: UUID
    let fromWaypointID: UUID
    let fromZoneID: UUID
    let toWaypointID: UUID
    let toZoneID: UUID
    var weight: Double
    var displayName: String?   // e.g. "Stairs (4th↔5th floor)"
}
```

These live in the **manifest** (`zones/manifest.json`), not in any individual zone's
graph — they're cross-cutting by nature.

### Creating a link (`LinkZonesView`)

The admin picks a "from zone" + waypoint and a "to zone" + waypoint
(`linkableWaypoints` prefers `.gateway`-type waypoints, falling back to `.location` for
backward compatibility). The weight is either:

1. **Auto-calculated** via `AdminARManager.calculateCrossZoneWeight` — this is the
   clever bit. It looks for a **reference image name common to both zones'
   `referenceImageNames`** (i.e. the same physical poster/marker is visible from both
   sides, e.g. mounted at a stairwell landing) that *also* has a recorded
   `ImageAnchorRecord` in *both* zones' graphs (§9 explains how those records get
   there). If found:
   ```swift
   relativeFrom = fromWaypoint.position - fromZoneImageAnchorRecord.position
   relativeTo   = toWaypoint.position   - toZoneImageAnchorRecord.position
   weight = distance(relativeFrom, relativeTo)
   ```
   I.e. it expresses both waypoints' positions *relative to the same physical anchor
   image* and measures the distance between those relative offsets — this is accurate
   regardless of how each zone's own coordinate origin happens to be oriented, because
   the shared image gives a common reference point translated into each zone's local
   frame.
2. **Manual fallback** — if no shared, recorded image anchor exists between the two
   zones, the admin types a distance in meters by hand.

`createCrossZoneEdge` then appends the `CrossZoneEdge` to `zoneManifest` and saves the
manifest. The existing-links list shows `fromZone → toZone`, the waypoint labels on each
side, and the weight; swipe-to-delete removes a link.

---

## 9. Image anchors: recording and the drift-correction system

This is the mechanism that keeps multi-session/multi-zone navigation accurate despite
ARKit relocalization drift, and it's the most subtle part of the Admin app.

### 9.1 What an `ImageAnchorRecord` stores

`ImageAnchorRecord` (`Shared/Models/CampusGraph.swift:11-74`) — stored inside each
zone's `CampusGraph.imageAnchorRecords` array:
```swift
struct ImageAnchorRecord: Codable, Hashable {
    let imageName: String
    let x, y, z: Double          // position in the zone's AUTHORED frame
    let rx, ry, rz, rw: Double?  // optional quaternion (rotation), nil for legacy records
}
```
The rotation fields are optional specifically so that old graphs recorded before
rotation tracking was added still decode correctly, falling back to identity rotation
(`hasAuthoredRotation`, `authoredRotation`, `authoredTransform` computed properties).

### 9.2 Recording a reference image (admin workflow)

1. Reference images themselves are physical assets the admin printed/placed in the
   real world; their *visual* definitions live in
   `Shared/Assets.xcassets/ARReferenceImages.arresourcegroup/` (an `.arresourcegroup`
   with `1.arreferenceimage` … `10.arreferenceimage`, each a PNG + physical size
   metadata). ARKit is configured to detect all of these (`config.detectionImages` in
   `runSession()`).
2. The admin taps **"Rec Image"** → `AdminARManager.startRecordingImage()`. This
   requires a `currentZone` to be selected, sets `isRecordingImage = true`, and calls
   `session.resetImageCallbackThrottles()` (clears the per-image throttle cache so the
   *next* tracked image fires its callback almost immediately instead of waiting up to
   2 seconds).
3. The admin physically points the camera at one of the printed reference images.
   ARKit recognizes it as an `ARImageAnchor`; the delegate's `didUpdate anchors:`/
   `didAdd anchors:` methods fire `onImageAnchorDetected(imageName, liveTransform)`.
4. `AdminARManager.handleImageAnchorDetected` sees `isRecordingImage == true`, so it:
   - Sets `isRecordingImage = false` (one-shot — only the next detected image is
     recorded, preventing accidentally recording the wrong poster).
   - Adds the image name to the **current zone's** `referenceImageNames` in the
     manifest and re-saves it.
   - Converts the *live* detected transform back into the *authored* frame via the
     **inverse of the current correction transform** (`session.correctionTransform.inverse
     * liveTransform`) — important because a correction may already be active from a
     previous image detection in the same session; this keeps every recorded pose in
     one consistent authored coordinate system regardless of when it was recorded.
   - Builds an `ImageAnchorRecord(imageName:transform:)` (full 4×4 transform → position
     + quaternion) and adds it to the zone's `CampusGraph.imageAnchorRecords` (replacing
     any prior record for that image name — `CampusGraph.addImageAnchorRecord`,
     `Models/CampusGraph.swift:168-175`), then saves the graph.
5. If `isRecordingImage` is false (normal operation, not actively recording), the same
   detection callback instead triggers **drift correction** (next section) — i.e. the
   *same* image-detection event either records a brand-new anchor pose, or refines the
   live correction, depending on admin intent at that moment.

### 9.3 Drift correction (applies continuously, not just during recording)

Once at least one reference image with a recorded `ImageAnchorRecord` is re-detected
during normal operation, `applyCorrectionFromImageAnchor` recomputes
`session.correctionTransform` so all rendering (markers, edges, tour preview) snaps back
into alignment with the physical space:

- `ARSessionManager.blendedCorrection(records:)` (`ARSessionManager.swift:191-237`)
  looks at every image anchor observed within the last `correctionBlendWindow` (5s) that
  has a matching recorded pose, and for each computes a single-anchor SE(3) correction
  candidate via `perAnchorCorrection`:
  ```
  delta_R = q_live * q_authored.inverse()
  delta_T = p_live - delta_R.act(p_authored)
  ```
  (If the authored record has no rotation — legacy data — `q_authored` is set equal to
  `q_live`, making the correction translation-only, matching old behavior.)
- All candidates are blended with weight `exp(-age / correctionBlendTau)` (tau = 2s) —
  more recently seen anchors dominate. Translations are weighted-averaged directly;
  quaternions are hemisphere-aligned (flipped if their dot product with a reference
  quaternion is negative, to avoid the "long way around" averaging artifact) and
  weighted-nlerp'd (not full slerp — acceptable for the small relative rotations drift
  correction produces, per the code comment).
- `correctionDeltaIsSignificant` gates whether the new blended correction is actually
  applied: only swaps in if it differs from the current correction by more than 1cm
  translation OR 0.5° rotation — this avoids constant micro-jitter re-renders.
- If significant, `AdminARManager.applyCorrectionFromImageAnchor` sets
  `session.correctionTransform = newCorrection`, then **fully re-renders**: clears and
  recreates every waypoint marker (markers bake the correction in at creation time, so
  they must be redrawn) and re-renders all edges, and reports the drift magnitude in cm
  in the status bar.

In short: reference images act as physical "ground truth" anchors. The admin records
each image's true pose once (in the authored frame); thereafter, any time ARKit
re-recognizes that image, the app compares where ARKit *currently* thinks the image is
(live frame) against where it was recorded (authored frame) and derives a rigid
correction to keep everything visually locked to the real world, blending multiple
recently-seen images for robustness.

---

## 10. Persistence summary — what's written, when, and how

| Data | File | Trigger | Write style |
|---|---|---|---|
| Zones + cross-zone edges | `zones/manifest.json` | zone create/rename/delete, image recorded (adds image name to zone), cross-zone edge create/delete | `JSONEncoder` (pretty + sorted keys) → background `Task.detached`, atomic write |
| Per-zone graph (waypoints, edges, tour path, image anchor records) | `zones/<zoneID>/graph.json` | every waypoint place/remove/undo, every edge add/remove, every tour mutation, every image anchor record, zone switch (saves outgoing zone first) | same — `CampusGraph.jsonData` → background task, atomic write |
| Per-zone ARWorldMap | `zones/<zoneID>/map.worldmap` | explicit "Save Map" button only (`saveWorldMap()`), requires `mappingQuality == .mapped` | `session.getCurrentWorldMap` → `NSKeyedArchiver.archivedData(requiringSecureCoding: true)` → background task, atomic write |

Notes:
- All file writes use `FileManager`'s atomic write option (`.atomic`) so a crash mid-write
  can't corrupt a previously-good file.
- Graph/manifest writes happen on `Task.detached(priority: .background)`; world map
  saves use `.background` priority too but are gated behind an explicit user action
  (since `getCurrentWorldMap` is comparatively expensive and should only run when the
  admin is satisfied with mapping quality).
- There's still a **legacy flat-file path** (`Documents/campusGraph.json` and
  `Documents/campus.worldmap`, no zone subdirectory) used only if `activeZoneID == nil`
  — this is what existed before zones were introduced, kept for backward compatibility.

### Example `graph.json` shape (per zone)
```json
{
  "edges": [
    { "id": "...", "fromID": "...", "toID": "...", "weight": 4.32 }
  ],
  "imageAnchorRecords": [
    { "imageName": "3", "x": 1.2, "y": 0.0, "z": -0.4,
      "rx": 0.0, "ry": 0.05, "rz": 0.0, "rw": 0.998 }
  ],
  "tourPath": { "name": "Campus Tour", "orderedWaypointIDs": ["...", "..."] },
  "waypoints": [
    { "id": "...", "type": "location", "label": "Library", "description": null,
      "x": 3.1, "y": 0.0, "z": 5.6, "zoneID": "..." },
    { "id": "...", "type": "gateway", "label": "Stairs A", "description": null,
      "x": -1.0, "y": 0.0, "z": 9.8, "zoneID": "..." }
  ]
}
```

### Example `manifest.json` shape
```json
{
  "zones": [
    { "id": "ZONE-A-UUID", "name": "Floor 3", "referenceImageNames": ["1", "2"] },
    { "id": "ZONE-B-UUID", "name": "Floor 4", "referenceImageNames": ["2", "5"] }
  ],
  "crossZoneEdges": [
    { "id": "...", "fromWaypointID": "...", "fromZoneID": "ZONE-A-UUID",
      "toWaypointID": "...", "toZoneID": "ZONE-B-UUID",
      "weight": 6.5, "displayName": "Stairs (3rd↔4th floor)" }
  ]
}
```
(Note image `"2"` is shared between both zones — that's what makes auto-weight
calculation for the cross-zone edge possible, per §8.)

---

## 11. Export (handing data to CampusUser)

`AdminMapperView`'s Export sheet offers three `ShareLink`s, all backed by
`AdminARManager` methods:

- **`exportZoneBundle()`** — saves current graph + manifest first, then copies the
  *entire* `zones/` directory to a temp folder (`tmp/CampusZones/`) and returns that
  folder URL for sharing. This is the **primary, recommended export path** — it
  contains everything: all zones' graphs, all zones' world maps, and the manifest with
  cross-zone edges.
- **`exportGraphFile()`** — exports just the *current* zone's `graph.json` as a single
  file (named `<zoneName>_graph.json`), for lighter-weight single-zone sharing.
- **`exportWorldMapFile()`** — exposes just the current zone's `map.worldmap` file
  (only available if it's been saved).

There's also a raw **JSON viewer sheet** (`jsonSheet`) showing
`adminManager.graph.jsonString` (pretty-printed, sorted keys) with its own `ShareLink`
for ad-hoc debugging/copy-paste.

The "Clear" actions (`clearCurrentZone()` deletes one zone's graph+worldmap files and
resets the AR session; `clearAll()` deletes the whole `zones/` directory and resets the
manifest/zone state to empty) are destructive, gated behind a confirmation alert in the
UI.

---

## 12. Quick mental model recap (for the next conversation)

- A **zone** = one independent ARKit world (own ARWorldMap) + one `CampusGraph` (its own
  waypoints/edges/tour/image-anchor-records), stored under `zones/<uuid>/`.
- A **waypoint** = a labeled (or hidden) 3D point in that zone's *authored* coordinate
  frame; type determines whether it's a selectable destination (`location`), a
  pathing-only point (`anchor`), or a cross-zone boundary point (`gateway`).
- An **edge** = an undirected, distance-weighted connection between two waypoints in the
  *same* zone — this is the graph Dijkstra runs over within a zone.
- A **cross-zone edge** = a manually-or-auto-weighted bridge between a waypoint in one
  zone and a waypoint in another zone, stored centrally in the manifest (not in either
  zone's graph) — this is what stitches per-zone graphs into one navigable whole.
- An **image anchor record** = the authored-frame pose of a physical reference image,
  used (a) to compute cross-zone edge weights via a shared physical landmark, and (b) to
  continuously correct AR drift by comparing recorded vs. currently-observed image
  poses.
- Everything an admin does (place, connect, record image, edit tour, link zones) is
  saved to disk immediately and atomically; nothing is batched until "export" — export
  just packages up what's already on disk.

The natural next question for CampusUser is: *given an imported `zones/` bundle, how does
it decide which zone to load first, how does it merge all zones + cross-zone edges into
one Dijkstra-able graph, and how does it detect/handle crossing from one zone's physical
space into another's mid-navigation?* (Partial hooks for this already exist in
`AdminARManager`/`Shared` — e.g. `CampusGraph.merged(zoneGraphs:crossZoneEdges:)` — but the
actual consumption logic lives in `CampusUser/AR/UserARManager.swift`, which is out of
scope for this report.)
