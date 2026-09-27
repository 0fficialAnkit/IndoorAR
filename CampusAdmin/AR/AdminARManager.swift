//
//  AdminARManager.swift
//  CampusAdmin
//

import UIKit
import SwiftUI
import RealityKit
import Foundation
import QuartzCore

// MARK: - Admin Mode

enum AdminMode: String, CaseIterable {
    case place = "Place"
    case connect = "Connect"
    case recordPath = "Walk"
}

// MARK: - Admin AR Manager

@Observable
class AdminARManager: NSObject {

    // MARK: - AR Session & Rendering

    let session: ARSessionManager
    let pathRenderer: PathRenderer

    // MARK: - Zone Data

    var zoneManifest = ZoneManifest()
    var currentZone: Zone?

    /// Whether the admin is waiting for the next image anchor to record it for the current zone.
    /// Deduplicated to avoid triggering SwiftUI layout passes that can starve Metal drawables.
    @ObservationIgnored private var _isRecordingImage: Bool = false
    var isRecordingImage: Bool {
        get {
            access(keyPath: \.isRecordingImage)
            return _isRecordingImage
        }
        set {
            if _isRecordingImage != newValue {
                withMutation(keyPath: \.isRecordingImage) {
                    _isRecordingImage = newValue
                }
            }
        }
    }

    // MARK: - Graph Data

    var graph = CampusGraph()

    // MARK: - Mode & Placement State

    var mode: AdminMode = .place
    var selectedType: WaypointType = .location
    var nextLabel: String = ""
    var pendingPlacePosition: SIMD3<Float>?
    var pendingPlaceType: WaypointType = .location
    var pendingDefaultLabel: String = ""
    var showNamePrompt: Bool = false

    // MARK: - Automation

    /// When true, any reference image seen for the first time in the current zone
    /// is recorded automatically (no need to tap "Rec Image" per marker). Markers
    /// already recorded fall through to drift correction as before.
    var autoRecordMarkers = true

    /// When true, the world map is saved automatically once mapping quality first
    /// reaches "Mapped" (throttled by `autoSaveMinInterval`) and when the app
    /// backgrounds — so the operator can't lose a scan by forgetting to tap Save.
    var autoSaveEnabled = true

    @ObservationIgnored private var lastAutoSaveTime: TimeInterval = 0
    @ObservationIgnored private let autoSaveMinInterval: TimeInterval = 20

    // MARK: - Path Recording (breadcrumb walk mode)

    /// True while the operator is walking a route and the app is auto-dropping
    /// connected anchor waypoints along the floor beneath the device.
    var isRecordingPath = false

    /// Number of breadcrumbs dropped in the current recording run (for live UI).
    var breadcrumbCount = 0

    /// The waypoint the next breadcrumb connects back to (the tail of the path).
    @ObservationIgnored private var breadcrumbTailID: UUID?
    /// Authored-frame position of the tail — the gate for "have we moved enough".
    @ObservationIgnored private var breadcrumbTailPos: SIMD3<Float>?

    /// Minimum distance (m) to travel from the tail before dropping the next anchor.
    private let breadcrumbSpacing: Float = 0.3
    /// A candidate drop within this distance (m) of an existing waypoint snaps to
    /// it instead — closing loops and joining crossing corridors automatically.
    private let breadcrumbSnapDistance: Float = 1.0

    // MARK: - Edge Creation State

    var edgeStartID: UUID?

    // MARK: - Computed

    var waypointCount: Int { graph.waypoints.count }
    var edgeCount: Int { graph.edges.count }

    var isGraphConnected: Bool {
        graph.waypoints.count < 2 || GraphValidator.isFullyConnected(graph)
    }

    var orphanCount: Int {
        GraphValidator.orphanedWaypoints(in: graph).count
    }

    var componentCount: Int {
        GraphValidator.connectedComponents(in: graph).count
    }

    // MARK: - Init

    override init() {
        let session = ARSessionManager()
        self.session = session
        self.pathRenderer = PathRenderer(arView: session.arView)
        super.init()

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        session.arView.addGestureRecognizer(tap)

        loadManifest()
        // Load zone data but don't call switchZone/runSession — the ARView isn't in the
        // view hierarchy yet. setup() (called from makeUIView) will start the session.
        if let first = zoneManifest.zones.first {
            currentZone = first
            session.activeZoneID = first.id
            session.skipWorldMap = (first.localizationMode == .imageAnchorOnly)
            session.ensureZoneDirectory(for: first.id)
        }
        loadGraph()

        session.onRelocalized = { [weak self] in
            self?.restoreMarkers()
        }

        session.onImageAnchorDetected = { [weak self] imageName, transform in
            self?.handleImageAnchorDetected(imageName: imageName, transform: transform)
        }

        session.onMappedReached = { [weak self] in
            self?.autoSaveWorldMapIfNeeded()
        }
    }

    // MARK: - Tap Handling

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard session.isReady else {
            session.status = "Wait for plane detection"
            return
        }
        guard !showNamePrompt else { return }

        let location = recognizer.location(in: session.arView)
        guard let worldPos = session.raycastOnFloor(from: location) else {
            session.status = "No floor hit — tap on a detected surface"
            return
        }

        let authoredPos = session.inverseTransform(worldPos)

        switch mode {
        case .place:
            handlePlaceTap(at: authoredPos)
        case .connect:
            handleEdgeTap(at: authoredPos)
        case .recordPath:
            session.status = isRecordingPath
                ? "Recording — just walk the route"
                : "Tap Start Walking to record a path"
        }
    }

    private func handlePlaceTap(at worldPos: SIMD3<Float>) {
        if selectedType == .location || selectedType == .gateway {
            let defaultLabel: String = switch selectedType {
            case .location:
                nextLabel.isEmpty ? "Location \(graph.locationWaypoints.count + 1)" : nextLabel
            case .gateway:
                nextLabel.isEmpty ? "Gateway \(graph.gatewayWaypoints.count + 1)" : nextLabel
            case .anchor:
                "A\(graph.anchorWaypoints.count + 1)"
            }

            pendingPlacePosition = worldPos
            pendingPlaceType = selectedType
            pendingDefaultLabel = defaultLabel
            showNamePrompt = true
            return
        }

        placeWaypoint(at: worldPos, type: selectedType, label: "A\(graph.anchorWaypoints.count + 1)")
    }

    func confirmPlacePendingLocation(name: String) {
        guard let pos = pendingPlacePosition else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = trimmed.isEmpty ? pendingDefaultLabel : trimmed

        placeWaypoint(at: pos, type: pendingPlaceType, label: finalLabel)

        pendingPlacePosition = nil
        showNamePrompt = false
        nextLabel = ""
    }

    func cancelPendingLocation() {
        pendingPlacePosition = nil
        showNamePrompt = false
        session.status = "Placement cancelled"
    }

    func placeWaypoint(at worldPos: SIMD3<Float>, type: WaypointType, label: String) {
        let waypoint = Waypoint(
            type: type,
            label: label,
            position: worldPos,
            zoneID: currentZone?.id
        )

        graph.addWaypoint(waypoint)
        session.placeWaypointMarker(for: waypoint)
        saveGraph()

        nextLabel = ""
        session.status = "Placed \(waypoint.type.rawValue): \(label)"
    }

    private func handleEdgeTap(at worldPos: SIMD3<Float>) {
        guard let nearest = findNearestWaypoint(to: worldPos) else {
            session.status = "No waypoint nearby — tap closer to a marker"
            return
        }

        if let startID = edgeStartID {
            // Second tap — create edge
            if startID == nearest.id {
                session.status = "Tap a different waypoint"
                return
            }
            if graph.hasEdge(between: startID, and: nearest.id) {
                session.status = "Edge already exists"
                cancelEdgeSelection()
                return
            }

            graph.addEdge(from: startID, to: nearest.id)
            saveGraph()
            pathRenderer.renderEdges(graph: graph)
            clearHighlight()

            let fromLabel = graph.getWaypoint(byID: startID)?.label ?? "?"
            session.status = "Edge: \(fromLabel) → \(nearest.label)"
            edgeStartID = nil
        } else {
            // First tap — select start waypoint
            edgeStartID = nearest.id
            highlightWaypoint(nearest)
            session.status = "Selected: \(nearest.label) → tap next waypoint"
        }
    }

    // MARK: - Nearest Waypoint

    func findNearestWaypoint(to position: SIMD3<Float>, maxDistance: Float = 0.5) -> Waypoint? {
        graph.waypoints
            .filter { simd_distance($0.simdPosition, position) <= maxDistance }
            .min(by: { simd_distance($0.simdPosition, position) < simd_distance($1.simdPosition, position) })
    }

    private var highlightEntity: Entity?

    private func highlightWaypoint(_ waypoint: Waypoint) {
        clearHighlight()
        let highlight = Entity()
        highlight.position = waypoint.simdPosition
        let ring = ModelEntity(
            mesh: .generateSphere(radius: 0.08),
            materials: [SimpleMaterial(color: .systemGreen.withAlphaComponent(0.3), isMetallic: false)]
        )
        highlight.addChild(ring)
        session.getOrCreateWaypointRoot().addChild(highlight)
        highlightEntity = highlight
    }

    private func clearHighlight() {
        if let highlight = highlightEntity {
            highlight.removeFromParent()
            highlightEntity = nil
        }
    }

    func cancelEdgeSelection() {
        edgeStartID = nil
        clearHighlight()
        session.status = "Edge selection cancelled"
    }

    // MARK: - Edge Management

    func removeEdge(_ edgeID: UUID) {
        graph.removeEdge(edgeID)
        saveGraph()
        pathRenderer.renderEdges(graph: graph)
    }

    // MARK: - Marker Management

    func restoreMarkers() {
        session.removeAllMarkers()
        for wp in graph.waypoints {
            session.placeWaypointMarker(for: wp)
        }
        pathRenderer.renderEdges(graph: graph)
        session.status = "Restored \(graph.waypoints.count) waypoints"
    }

    func removeWaypoint(_ id: UUID) {
        graph.removeWaypoint(id)
        saveGraph()
        restoreMarkers()
    }

    /// Restarts the AR session to recover from a frozen camera feed.
    /// All persisted data (zones, waypoints, edges, world maps) is retained.
    /// Markers and edges are re-rendered after relocalization.
    func refreshSession() {
        cancelEdgeSelection()
        pathRenderer.clearAll()
        session.refreshSession()
        // Markers will be restored via onRelocalized callback if a world map exists,
        // or we restore immediately for a fresh session.
        if !session.isRelocalizing {
            restoreMarkers()
        }
    }

    func undoLastWaypoint() {
        guard let last = graph.waypoints.last else { return }
        removeWaypoint(last.id)
        session.status = "Removed last waypoint"
    }

    // MARK: - Path Recording

    /// Begins breadcrumb recording. The operator walks the route; `recordBreadcrumbTick`
    /// (driven by camera-position updates) drops connected anchors along the way.
    func startPathRecording() {
        guard currentZone != nil else {
            session.status = "Create a zone first"
            return
        }
        guard session.isReady else {
            session.status = "Wait for tracking before walking"
            return
        }
        mode = .recordPath
        isRecordingPath = true
        breadcrumbCount = 0
        breadcrumbTailID = nil
        breadcrumbTailPos = nil
        session.status = "Recording path — walk slowly along the route"
    }

    func stopPathRecording() {
        guard isRecordingPath else { return }
        isRecordingPath = false
        breadcrumbTailID = nil
        breadcrumbTailPos = nil
        saveGraph()
        session.status = "Path recorded — \(breadcrumbCount) anchor\(breadcrumbCount == 1 ? "" : "s") added"
    }

    /// Called on each camera-position update while recording. Drops a new anchor
    /// (auto-connected to the previous one) once the device has moved
    /// `breadcrumbSpacing` metres, or snaps to a nearby existing waypoint to close
    /// loops and join crossing corridors.
    func recordBreadcrumbTick() {
        guard isRecordingPath, session.isReady, currentZone != nil else { return }
        guard let liveFloor = session.floorPointBelowCamera() else { return }
        let pos = session.inverseTransform(liveFloor)

        // Seed the tail on the first tick: reuse a nearby waypoint if one exists so
        // the new path joins the existing graph, otherwise start a fresh anchor.
        guard let tailID = breadcrumbTailID, let tailPos = breadcrumbTailPos else {
            if let existing = findNearestWaypoint(to: pos, maxDistance: breadcrumbSnapDistance) {
                breadcrumbTailID = existing.id
                breadcrumbTailPos = existing.simdPosition
            } else {
                let wp = dropBreadcrumb(at: pos)
                breadcrumbTailID = wp.id
                breadcrumbTailPos = wp.simdPosition
            }
            return
        }

        // Wait until we've travelled far enough from the current tail.
        guard simd_distance(pos, tailPos) >= breadcrumbSpacing else { return }

        // Loop closure / junction: snap to an existing waypoint (other than the tail).
        if let existing = nearestWaypoint(excluding: tailID, to: pos, maxDistance: breadcrumbSnapDistance) {
            connectBreadcrumb(from: tailID, to: existing.id)
            breadcrumbTailID = existing.id
            breadcrumbTailPos = existing.simdPosition
            return
        }

        // Otherwise drop a fresh anchor and chain it to the tail.
        let wp = dropBreadcrumb(at: pos)
        connectBreadcrumb(from: tailID, to: wp.id)
        breadcrumbTailID = wp.id
        breadcrumbTailPos = wp.simdPosition
    }

    /// Creates and renders an anchor waypoint at an authored-frame floor position.
    @discardableResult
    private func dropBreadcrumb(at authoredPos: SIMD3<Float>) -> Waypoint {
        let wp = Waypoint(
            type: .anchor,
            label: "A\(graph.anchorWaypoints.count + 1)",
            position: authoredPos,
            zoneID: currentZone?.id
        )
        graph.addWaypoint(wp)
        session.placeWaypointMarker(for: wp)
        breadcrumbCount += 1
        saveGraph()
        session.status = "Path: \(breadcrumbCount) anchor\(breadcrumbCount == 1 ? "" : "s") dropped"
        return wp
    }

    private func connectBreadcrumb(from: UUID, to: UUID) {
        guard from != to, !graph.hasEdge(between: from, and: to) else { return }
        graph.addEdge(from: from, to: to)
        saveGraph()
        pathRenderer.renderEdges(graph: graph)
    }

    /// Nearest waypoint to `position` within `maxDistance`, excluding one id.
    private func nearestWaypoint(excluding excludeID: UUID, to position: SIMD3<Float>, maxDistance: Float) -> Waypoint? {
        graph.waypoints
            .filter { $0.id != excludeID && simd_distance($0.simdPosition, position) <= maxDistance }
            .min(by: { simd_distance($0.simdPosition, position) < simd_distance($1.simdPosition, position) })
    }

    // MARK: - Zone Management

    func createZone(name: String, localizationMode: LocalizationMode = .worldMap) {
        let zone = Zone(name: name, localizationMode: localizationMode)
        zoneManifest.addZone(zone)
        
        let zoneID = zone.id
        let dir = session.zonesDir.appendingPathComponent(zoneID.uuidString)
        
        Task.detached(priority: .background) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            await MainActor.run { [weak self] in
                self?.saveManifest()
                self?.switchZone(zone)
            }
        }
    }

    /// A new location must have a new authored coordinate frame and zone ID.
    /// Starting it in the current zone would mix waypoints from unrelated AR sessions.
    func startNewLocation(name: String, localizationMode: LocalizationMode = .worldMap) {
        if isRecordingPath { stopPathRecording() }
        cancelEdgeSelection()
        if currentZone != nil { saveGraph() }
        pathRenderer.clearAll()
        session.removeAllMarkers()
        let zone = Zone(name: name, localizationMode: localizationMode)
        zoneManifest.addZone(zone)
        currentZone = zone
        session.activeZoneID = zone.id
        session.skipWorldMap = (localizationMode == .imageAnchorOnly)
        session.ensureZoneDirectory(for: zone.id)
        graph = CampusGraph()
        saveManifest()
        saveGraph()
        session.runSession()
    }

    func switchZone(_ zone: Zone) {
        // Save current zone's data before switching (only if a zone is active)
        if currentZone != nil, session.activeZoneID != nil {
            saveGraph()
        }

        // Clear scene
        cancelEdgeSelection()
        pathRenderer.clearAll()
        session.removeAllMarkers()

        // Switch
        currentZone = zone
        session.activeZoneID = zone.id
        session.skipWorldMap = (zone.localizationMode == .imageAnchorOnly)
        
        let zoneID = zone.id
        let graphURL = session.graphURL
        let worldMapURL = session.worldMapURL
        let dir = session.zonesDir.appendingPathComponent(zoneID.uuidString)

        Task.detached(priority: .userInitiated) { [weak self] in
            // Ensure directory
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            
            // Load graph data
            let graphData = try? Data(contentsOf: graphURL)
            let loadedGraph = graphData.flatMap { CampusGraph.from(jsonData: $0) } ?? CampusGraph()
            
            // Check world map exists
            let hasWorldMap = FileManager.default.fileExists(atPath: worldMapURL.path)
            
            await MainActor.run {
                guard let self = self, self.currentZone?.id == zoneID else { return }
                self.graph = loadedGraph
                self.session.status = "Zone: \(zone.name)"
                
                // Only restart the session if the zone has a saved world map to relocalize from,
                // OR if it's an image-anchor-only zone (which skips the world map).
                // Unnecessary restarts tear down and rebuild the camera pipeline, which can
                // exhaust GPU/camera resources on some devices.
                if hasWorldMap || self.session.skipWorldMap {
                    self.session.runSession()
                }
            }
        }
    }

    func deleteZone(_ zoneID: UUID) {
        let wasActive = currentZone?.id == zoneID

        // Clear current zone reference BEFORE switchZone so it doesn't save to the deleted zone
        if wasActive {
            currentZone = nil
            session.activeZoneID = nil
        }

        // Remove zone directory in the background to prevent main thread blocking
        let zoneDir = session.zonesDir.appendingPathComponent(zoneID.uuidString)
        Task.detached(priority: .background) {
            try? FileManager.default.removeItem(at: zoneDir)
        }

        zoneManifest.removeZone(zoneID)
        saveManifest()

        // If deleting the active zone, switch to first remaining or fully reset.
        // Defer to next run loop so SwiftUI processes the manifest/zone state
        // changes before we do heavy work (session restart, scene cleanup).
        if wasActive {
            cancelEdgeSelection()
            pathRenderer.clearAll()
            session.removeAllMarkers()

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if let first = self.zoneManifest.zones.first {
                    self.switchZone(first)
                } else {
                    self.graph = CampusGraph()
                    self.session.resetSession()
                    self.session.status = "No zones — create one to start"
                }
            }
        }
    }

    func renameZone(_ zoneID: UUID, to newName: String) {
        guard var zone = zoneManifest.zone(byID: zoneID) else { return }
        zone.name = newName
        zoneManifest.updateZone(zone)
        saveManifest()
        if currentZone?.id == zoneID {
            currentZone = zone
        }
    }

    func setLocalizationMode(_ mode: LocalizationMode, for zoneID: UUID) {
        guard var zone = zoneManifest.zone(byID: zoneID) else { return }
        zone.localizationMode = mode
        zoneManifest.updateZone(zone)
        saveManifest()
        if currentZone?.id == zoneID {
            currentZone = zone
            session.skipWorldMap = (mode == .imageAnchorOnly)
            session.status = "\(zone.name): set to \(mode == .imageAnchorOnly ? "Outdoor" : "Indoor")"
        }
    }

    // MARK: - Image Recording

    private func handleImageAnchorDetected(imageName: String, transform: simd_float4x4) {
        guard let zone = currentZone else { return }

        // Explicit manual capture always wins.
        if isRecordingImage {
            isRecordingImage = false
            let record = recordImageAnchor(imageName: imageName, transform: transform, zone: zone)
            session.status = "Recorded image '\(imageName)' at (\(String(format: "%.2f, %.2f, %.2f", record.x, record.y, record.z)))"
            return
        }

        // Auto-record: the first time a marker is seen in this zone, register it
        // automatically so the operator doesn't have to tap "Rec Image" for each
        // one. Markers already recorded fall through to drift correction below.
        if autoRecordMarkers, graph.imageAnchorRecord(named: imageName) == nil {
            _ = recordImageAnchor(imageName: imageName, transform: transform, zone: zone)
            session.status = "Auto-recorded marker '\(imageName)' (\(graph.imageAnchorRecords.count) total)"
            return
        }

        applyCorrectionFromImageAnchor(imageName: imageName, transform: transform)
    }

    /// Registers an image marker for the current zone: links its name in the
    /// manifest and stores its authored pose in the graph. Identical work for the
    /// manual and auto-record paths. Returns the stored record.
    @discardableResult
    private func recordImageAnchor(imageName: String, transform: simd_float4x4, zone: Zone) -> ImageAnchorRecord {
        // Link image name to zone in manifest
        zoneManifest.addImageName(imageName, toZone: zone.id)
        saveManifest()
        currentZone = zoneManifest.zone(byID: zone.id)

        // Record the image anchor's world pose in the graph for accuracy correction.
        // MUST be stored in the canonical authored coordinate frame! If a drift
        // correction is already active, the raw live transform is offset.
        let authoredTransform = session.inverseTransform(transform)
        let record = ImageAnchorRecord(imageName: imageName, transform: authoredTransform)
        graph.addImageAnchorRecord(record)
        saveGraph()
        return record
    }

    private func applyCorrectionFromImageAnchor(imageName: String, transform: simd_float4x4) {
        guard session.isReady else { return }

        guard let newCorrection = session.blendedCorrection(
            records: { [graph] name in graph.imageAnchorRecord(named: name) }
        ) else { return }

        let previous = session.correctionTransform
        
        let isFirstCorrection = session.skipWorldMap && !session.hasCorrectionApplied
        
        guard session.correctionDeltaIsSignificant(newCorrection, vs: previous) || isFirstCorrection else { return }

        session.correctionTransform = newCorrection
        session.updateWaypointRootCorrection(newCorrection)
        pathRenderer.updateCorrection(newCorrection)

        if isFirstCorrection {
            restoreMarkers()
        }

        let pPrev = SIMD3<Float>(previous.columns.3.x, previous.columns.3.y, previous.columns.3.z)
        let pNew = SIMD3<Float>(newCorrection.columns.3.x, newCorrection.columns.3.y, newCorrection.columns.3.z)
        let driftCm = simd_length(pNew - pPrev) * 100
        session.status = "Accuracy improved (drift: \(String(format: "%.0fcm", driftCm)))"
    }

    func startRecordingImage() {
        guard currentZone != nil else {
            session.status = "Create a zone first"
            return
        }
        isRecordingImage = true
        session.status = "Point camera at a reference image..."

        // Don't call fireCallbackForExistingImageAnchors() — it fires for ALL
        // tracked anchors and may record the wrong one. Instead, rely on
        // session(_:didUpdate anchors:) which will fire the callback for the
        // actively tracked anchor within ~2 seconds.
        // Reset throttle timers so the next tracked anchor fires immediately.
        session.resetImageCallbackThrottles()
    }

    func cancelRecordingImage() {
        isRecordingImage = false
        session.status = "Image recording cancelled"
    }

    // MARK: - Cross-Zone Edge Management

    /// Loads a zone's graph from disk (without switching to it).
    func loadGraphForZone(_ zoneID: UUID) -> CampusGraph? {
        let url = session.zonesDir
            .appendingPathComponent(zoneID.uuidString)
            .appendingPathComponent("graph.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return CampusGraph.from(jsonData: data)
    }

    /// Applies an offline edit to exactly one zone and returns the saved graph.
    /// Keeping graph writes ordered prevents an earlier background save from
    /// overwriting a later preview edit.
    @discardableResult
    func editGraphForZone(_ zoneID: UUID, _ edit: (inout CampusGraph) -> Void) -> CampusGraph? {
        guard zoneManifest.zone(byID: zoneID) != nil else { return nil }
        var edited: CampusGraph
        if currentZone?.id == zoneID {
            edited = graph
        } else {
            guard let stored = loadGraphForZone(zoneID) else { return nil }
            edited = stored
        }
        edit(&edited)
        edited.buildIndices()
        guard let data = edited.jsonData else { return nil }
        let url = session.zonesDir.appendingPathComponent(zoneID.uuidString).appendingPathComponent("graph.json")
        guard (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        if currentZone?.id == zoneID {
            graph = edited
            if session.isReady { restoreMarkers() }
        }
        return edited
    }

    func deleteWaypointForPreview(_ id: UUID, zoneID: UUID) -> CampusGraph? {
        guard let result = editGraphForZone(zoneID, { $0.removeWaypoint(id) }) else { return nil }
        let oldCount = zoneManifest.crossZoneEdges.count
        zoneManifest.crossZoneEdges.removeAll {
            ($0.fromZoneID == zoneID && $0.fromWaypointID == id) ||
            ($0.toZoneID == zoneID && $0.toWaypointID == id)
        }
        if zoneManifest.crossZoneEdges.count != oldCount { saveManifest() }
        return result
    }

    /// Returns all boundary-eligible waypoints (locations) across all zones for cross-zone linking.
    func allLocationWaypoints() -> [(zone: Zone, waypoint: Waypoint)] {
        // Save current graph first
        saveGraph()

        var result: [(zone: Zone, waypoint: Waypoint)] = []
        for zone in zoneManifest.zones {
            let graph: CampusGraph
            if zone.id == currentZone?.id {
                graph = self.graph
            } else if let loaded = loadGraphForZone(zone.id) {
                graph = loaded
            } else {
                continue
            }
            for wp in graph.locationWaypoints {
                result.append((zone, wp))
            }
        }
        return result
    }

    /// Calculates cross-zone edge weight using a shared image anchor as a coordinate bridge.
    ///
    /// Both zones record the boundary image anchor's position in their own coordinate system.
    /// We transform both waypoints into anchor-relative coordinates and compute the distance
    /// between them. This is accurate regardless of where the anchor sits relative to the edge.
    ///
    /// Returns nil if no shared image anchor with recorded positions exists between the zones.
    func calculateCrossZoneWeight(
        fromWaypointID: UUID, fromZoneID: UUID,
        toWaypointID: UUID, toZoneID: UUID
    ) -> Double? {
        let fromGraph: CampusGraph
        if fromZoneID == currentZone?.id {
            fromGraph = graph
        } else {
            guard let loaded = loadGraphForZone(fromZoneID) else { return nil }
            fromGraph = loaded
        }

        let toGraph: CampusGraph
        if toZoneID == currentZone?.id {
            toGraph = graph
        } else {
            guard let loaded = loadGraphForZone(toZoneID) else { return nil }
            toGraph = loaded
        }

        guard let fromWP = fromGraph.getWaypoint(byID: fromWaypointID),
              let toWP = toGraph.getWaypoint(byID: toWaypointID) else { return nil }

        // Find shared image between the two zones with recorded positions in both graphs
        let fromZone = zoneManifest.zone(byID: fromZoneID)
        let toZone = zoneManifest.zone(byID: toZoneID)
        let sharedImages = Set(fromZone?.referenceImageNames ?? [])
            .intersection(toZone?.referenceImageNames ?? [])

        for imageName in sharedImages {
            if let fromRecord = fromGraph.imageAnchorRecord(named: imageName),
               let toRecord = toGraph.imageAnchorRecord(named: imageName) {
                // Transform both waypoints into anchor-relative coordinates,
                // then compute the distance between them.
                let relativeFrom = fromWP.simdPosition - fromRecord.simdPosition
                let relativeTo = toWP.simdPosition - toRecord.simdPosition
                return Double(simd_distance(relativeFrom, relativeTo))
            }
        }

        return nil
    }

    func createCrossZoneEdge(
        fromWaypointID: UUID,
        fromZoneID: UUID,
        toWaypointID: UUID,
        toZoneID: UUID,
        weight: Double,
        displayName: String? = nil
    ) {
        let edge = CrossZoneEdge(
            fromWaypointID: fromWaypointID,
            fromZoneID: fromZoneID,
            toWaypointID: toWaypointID,
            toZoneID: toZoneID,
            weight: weight,
            displayName: displayName
        )
        zoneManifest.addCrossZoneEdge(edge)
        saveManifest()
        session.status = "Cross-zone edge created"
    }

    func removeCrossZoneEdge(_ id: UUID) {
        zoneManifest.removeCrossZoneEdge(id)
        saveManifest()
    }

    // MARK: - Persistence

    func saveManifest() {
        let dir = session.zonesDir
        let url = session.manifestURL
        guard let data = zoneManifest.jsonData else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private func loadManifest() {
        guard let data = try? Data(contentsOf: session.manifestURL),
              let loaded = ZoneManifest.from(jsonData: data) else { return }
        zoneManifest = loaded
    }

    func saveGraph() {
        let activeZoneID = session.activeZoneID
        let url = session.graphURL
        guard let data = graph.jsonData else { return }
        if let activeZoneID {
            session.ensureZoneDirectory(for: activeZoneID)
        }
        try? data.write(to: url, options: .atomic)
    }

    private func loadGraph() {
        guard let data = try? Data(contentsOf: session.graphURL),
              let loaded = CampusGraph.from(jsonData: data) else {
            graph = CampusGraph()
            return
        }
        graph = loaded
    }

    func saveWorldMap() {
        session.saveWorldMap { [weak self] success in
            guard let self, success else { return }
            self.saveGraph()
            let zoneName = self.currentZone?.name ?? "default"
            self.session.status = "Saved world map for \(zoneName) + \(self.graph.waypoints.count) waypoints"
        }
    }

    // MARK: - Auto-Save

    /// Saves the world map automatically when quality first reaches "Mapped",
    /// throttled so repeated `.mapped` transitions don't thrash the disk. No-op
    /// when auto-save is off, no zone is active, or quality isn't good enough.
    private func autoSaveWorldMapIfNeeded() {
        guard autoSaveEnabled, currentZone != nil, session.canSaveWorldMap else { return }

        let now = CACurrentMediaTime()
        guard now - lastAutoSaveTime >= autoSaveMinInterval else { return }
        lastAutoSaveTime = now

        session.saveWorldMap { [weak self] success in
            guard let self, success else { return }
            self.saveGraph()
            let zoneName = self.currentZone?.name ?? "default"
            self.session.status = "Auto-saved world map for \(zoneName)"
        }
    }

    /// Flushes graph + manifest (and the world map when quality allows) as the app
    /// leaves the foreground, so an interrupted session isn't lost. Bypasses the
    /// throttle since this is a one-shot lifecycle event.
    func saveOnBackground() {
        guard currentZone != nil else { return }
        saveGraph()
        saveManifest()
        if autoSaveEnabled, session.canSaveWorldMap {
            lastAutoSaveTime = CACurrentMediaTime()
            session.saveWorldMap { [weak self] success in
                guard let self, success else { return }
                self.saveGraph()
            }
        }
    }

    // MARK: - Tour Path

    var tourStopCount: Int {
        graph.tourPath?.orderedWaypointIDs.count ?? 0
    }

    func addTourStop(_ waypointID: UUID) {
        if graph.tourPath == nil {
            graph.tourPath = TourPath(name: "Campus Tour", orderedWaypointIDs: [])
        }
        graph.tourPath?.orderedWaypointIDs.append(waypointID)
        saveGraph()
    }

    func removeTourStops(at offsets: IndexSet) {
        graph.tourPath?.orderedWaypointIDs.remove(atOffsets: offsets)
        saveGraph()
    }

    func moveTourStop(from source: IndexSet, to destination: Int) {
        graph.tourPath?.orderedWaypointIDs.move(fromOffsets: source, toOffset: destination)
        saveGraph()
    }

    func updateTourName(_ name: String) {
        if graph.tourPath == nil {
            graph.tourPath = TourPath(name: name, orderedWaypointIDs: [])
        } else {
            graph.tourPath?.name = name
        }
        saveGraph()
    }

    func previewTourPath() {
        pathRenderer.clearPath()
        guard let tourPath = graph.tourPath,
              tourPath.orderedWaypointIDs.count >= 2 else {
            session.status = "Tour needs at least 2 stops"
            return
        }

        var allPositions: [SIMD3<Float>] = []
        var unreachableSegments = 0

        for i in 0..<(tourPath.orderedWaypointIDs.count - 1) {
            let fromID = tourPath.orderedWaypointIDs[i]
            let toID = tourPath.orderedWaypointIDs[i + 1]

            if let path = Dijkstra.shortestPath(in: graph, from: fromID, to: toID) {
                for (j, wpID) in path.enumerated() {
                    if !allPositions.isEmpty && j == 0 { continue }
                    if let wp = graph.getWaypoint(byID: wpID) {
                        allPositions.append(wp.simdPosition)
                    }
                }
            } else {
                unreachableSegments += 1
            }
        }

        pathRenderer.renderPath(positions: allPositions)

        if unreachableSegments > 0 {
            session.status = "Tour preview: \(unreachableSegments) unreachable segment(s)"
        } else {
            session.status = "Tour preview: \(tourPath.orderedWaypointIDs.count) stops"
        }
    }

    func clearTourPreview() {
        pathRenderer.clearPath()
    }

    // MARK: - Export

    /// Creates a temporary copy of the entire zones directory for sharing.
    func exportZoneBundle() -> URL? {
        // Ensure current zone data is saved
        saveGraph()
        saveManifest()

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("CampusZones")

        // Clean up any previous export
        try? fm.removeItem(at: tempDir)

        guard fm.fileExists(atPath: session.zonesDir.path) else { return nil }
        do {
            try fm.copyItem(at: session.zonesDir, to: tempDir)
            return tempDir
        } catch {
            session.status = "Export failed: \(error.localizedDescription)"
            return nil
        }
    }

    /// Returns a temporary file URL for the current zone's graph JSON, suitable for sharing.
    func exportGraphFile() -> URL? {
        guard let data = graph.jsonData else { return nil }
        let name = currentZone?.name ?? "campusGraph"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(name)_graph.json")
        try? data.write(to: url, options: .atomic)
        return url
    }

    /// Returns the world map file URL if it exists.
    func exportWorldMapFile() -> URL? {
        let url = session.worldMapURL
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Import

    /// Imports a zone bundle (a directory containing `manifest.json` + per-zone subdirectories
    /// with `graph.json` and `map.worldmap`), replacing all existing zone data.
    ///
    /// After import, the admin can switch to any imported zone and resume mapping:
    /// - **worldMap zones**: `switchZone` loads the imported `map.worldmap` → ARKit
    ///   relocalizes into the original coordinate frame → waypoints appear correctly.
    /// - **imageAnchorOnly zones**: `switchZone` skips the world map and waits for a
    ///   marker scan → `relocalizeFromImageAnchor` applies a yaw-only correction from
    ///   the stored `ImageAnchorRecord` → waypoints appear correctly.
    ///
    /// - Parameter sourceURL: A security-scoped URL pointing to the zone bundle directory
    ///   (e.g. from `.fileImporter` or AirDrop).
    func importZoneBundle(from sourceURL: URL) {
        let accessing = sourceURL.startAccessingSecurityScopedResource()

        let zonesDir = session.zonesDir
        let fm = FileManager.default


        Task.detached(priority: .userInitiated) { [weak self] in
            defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }
            do {
                // 1. Copy to a temp directory (sourceURL may be read-only / sandboxed)
                let tempDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try fm.copyItem(at: sourceURL, to: tempDir)

                // 2. Validate manifest
                let manifestURL = tempDir.appendingPathComponent("manifest.json")
                guard let data = try? Data(contentsOf: manifestURL),
                      let newManifest = ZoneManifest.from(jsonData: data) else {
                    try? fm.removeItem(at: tempDir)
                    throw NSError(
                        domain: "CampusAdmin", code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Invalid or missing manifest.json in the bundle."]
                    )
                }

                // 3. Atomically replace the existing zones directory
                if fm.fileExists(atPath: zonesDir.path) {
                    _ = try fm.replaceItemAt(zonesDir, withItemAt: tempDir,
                                             backupItemName: nil,
                                             options: .usingNewMetadataOnly)
                } else {
                    try fm.moveItem(at: tempDir, to: zonesDir)
                }

                // 4. Update state on the main actor
                await MainActor.run {
                    guard let self else { return }

                    // Clear current scene
                    self.cancelEdgeSelection()
                    self.pathRenderer.clearAll()
                    self.session.removeAllMarkers()

                    // Reset zone state
                    self.currentZone = nil
                    self.session.activeZoneID = nil
                    self.graph = CampusGraph()

                    // Load the imported manifest
                    self.zoneManifest = newManifest

                    let zoneCount = newManifest.zones.count
                    self.session.status = "Imported \(zoneCount) zone\(zoneCount == 1 ? "" : "s") — select a zone to resume mapping"
                }
            } catch {
                await MainActor.run {
                    self?.session.status = "Import failed: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Clear

    /// Clears the current zone's graph and world map.
    func clearCurrentZone() {
        cancelEdgeSelection()
        pathRenderer.clearAll()
        session.resetSession()
        graph = CampusGraph()

        try? FileManager.default.removeItem(at: session.graphURL)
        try? FileManager.default.removeItem(at: session.worldMapURL)

        session.status = "Cleared zone data"
    }

    /// Clears all zones and data.
    func clearAll() {
        cancelEdgeSelection()
        pathRenderer.clearAll()
        session.resetSession()
        graph = CampusGraph()

        try? FileManager.default.removeItem(at: session.zonesDir)
        zoneManifest = ZoneManifest()
        currentZone = nil
        session.activeZoneID = nil

        session.status = "Cleared all data"
    }
}
