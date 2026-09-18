//
//  CampusGraph.swift
//  Shared
//

import Foundation
import simd

// MARK: - Image Anchor Record

struct ImageAnchorRecord: Codable, Hashable {
    let imageName: String
    let x: Double
    let y: Double
    let z: Double
    // Authored rotation as quaternion components. Optional so old graphs
    // (translation-only records) decode without rotation and fall back
    // to identity rotation, preserving prior behavior.
    let rx: Double?
    let ry: Double?
    let rz: Double?
    let rw: Double?
    /// Optional GPS geo-tag captured at authoring (Phase 2 of the GPS/AR fusion plan).
    /// One geo-tagged marker pins a zone's local↔ENU frame; consumed by GlimpseGU.
    /// All nil ⇒ no geo-tag; marker still works as before. Keys byte-identical to GlimpseGU.
    let latitude: Double?
    let longitude: Double?
    let trueHeadingDeg: Double?

    init(imageName: String, x: Double, y: Double, z: Double) {
        self.imageName = imageName
        self.x = x
        self.y = y
        self.z = z
        self.rx = nil; self.ry = nil; self.rz = nil; self.rw = nil
        self.latitude = nil; self.longitude = nil; self.trueHeadingDeg = nil
    }

    init(imageName: String, position: SIMD3<Float>) {
        self.imageName = imageName
        self.x = Double(position.x)
        self.y = Double(position.y)
        self.z = Double(position.z)
        self.rx = nil; self.ry = nil; self.rz = nil; self.rw = nil
        self.latitude = nil; self.longitude = nil; self.trueHeadingDeg = nil
    }

    init(imageName: String, transform: simd_float4x4,
         latitude: Double? = nil, longitude: Double? = nil, trueHeadingDeg: Double? = nil) {
        self.imageName = imageName
        self.x = Double(transform.columns.3.x)
        self.y = Double(transform.columns.3.y)
        self.z = Double(transform.columns.3.z)
        let q = simd_quaternion(transform)
        self.rx = Double(q.vector.x)
        self.ry = Double(q.vector.y)
        self.rz = Double(q.vector.z)
        self.rw = Double(q.vector.w)
        self.latitude = latitude
        self.longitude = longitude
        self.trueHeadingDeg = trueHeadingDeg
    }

    var simdPosition: SIMD3<Float> {
        SIMD3(Float(x), Float(y), Float(z))
    }

    /// Authored quaternion. Identity if no rotation was recorded.
    var authoredRotation: simd_quatf {
        guard let rx, let ry, let rz, let rw else {
            return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        }
        return simd_quatf(ix: Float(rx), iy: Float(ry), iz: Float(rz), r: Float(rw))
    }

    var hasAuthoredRotation: Bool {
        rx != nil && ry != nil && rz != nil && rw != nil
    }

    /// True when this marker carries a GPS geo-tag (position at least).
    var hasGeoTag: Bool { latitude != nil && longitude != nil }

    /// Authored 4×4 transform. Falls back to identity rotation when not recorded.
    var authoredTransform: simd_float4x4 {
        var t = simd_float4x4(authoredRotation)
        t.columns.3 = SIMD4(simdPosition, 1)
        return t
    }
}

// MARK: - Campus Graph

struct CampusGraph: Codable {
    var waypoints: [Waypoint]
    var edges: [Edge]
    var tourPath: TourPath?
    var imageAnchorRecords: [ImageAnchorRecord]

    enum CodingKeys: String, CodingKey {
        case waypoints
        case edges
        case tourPath
        case imageAnchorRecords
    }

    private(set) var waypointIndex: [UUID: Waypoint] = [:]
    private(set) var adjacencyList: [UUID: [(waypoint: Waypoint, edge: Edge)]] = [:]

    init(
        waypoints: [Waypoint] = [],
        edges: [Edge] = [],
        tourPath: TourPath? = nil,
        imageAnchorRecords: [ImageAnchorRecord] = []
    ) {
        self.waypoints = waypoints
        self.edges = edges
        self.tourPath = tourPath
        self.imageAnchorRecords = imageAnchorRecords
        buildIndices()
    }

    mutating func buildIndices() {
        waypointIndex = Dictionary(uniqueKeysWithValues: waypoints.map { ($0.id, $0) })
        adjacencyList.removeAll(keepingCapacity: true)
        
        for wp in waypoints {
            adjacencyList[wp.id] = []
        }
        
        for edge in edges {
            guard let fromWP = waypointIndex[edge.fromID],
                  let toWP = waypointIndex[edge.toID] else { continue }
            adjacencyList[edge.fromID]?.append((toWP, edge))
            adjacencyList[edge.toID]?.append((fromWP, edge))
        }
    }

    // MARK: - Waypoint Lookups

    func getWaypoint(byID id: UUID) -> Waypoint? {
        waypointIndex[id]
    }

    var locationWaypoints: [Waypoint] {
        waypoints.filter { $0.isLocation }
    }

    var anchorWaypoints: [Waypoint] {
        waypoints.filter { $0.isAnchor }
    }

    var gatewayWaypoints: [Waypoint] {
        waypoints.filter { $0.isGateway }
    }

    /// All waypoints that can be selected as navigation destinations (locations and gateways).
    var navigableWaypoints: [Waypoint] {
        waypoints.filter { $0.isLocation || $0.isGateway }
    }

    // MARK: - Edge Lookups

    func edges(for waypointID: UUID) -> [Edge] {
        adjacencyList[waypointID]?.map { $0.edge } ?? []
    }

    func neighbors(of waypointID: UUID) -> [(waypoint: Waypoint, edge: Edge)] {
        adjacencyList[waypointID] ?? []
    }

    func hasEdge(between a: UUID, and b: UUID) -> Bool {
        edges.contains { ($0.fromID == a && $0.toID == b) || ($0.fromID == b && $0.toID == a) }
    }

    // MARK: - Image Anchor Lookups

    func imageAnchorRecord(named imageName: String) -> ImageAnchorRecord? {
        imageAnchorRecords.first { $0.imageName == imageName }
    }

    // MARK: - Mutations

    mutating func addWaypoint(_ waypoint: Waypoint) {
        waypoints.append(waypoint)
        buildIndices()
    }

    mutating func addEdge(from: UUID, to: UUID) {
        guard let wp1 = getWaypoint(byID: from),
              let wp2 = getWaypoint(byID: to),
              !hasEdge(between: from, and: to),
              from != to
        else { return }
        edges.append(Edge(from: wp1, to: wp2))
        buildIndices()
    }

    mutating func removeWaypoint(_ id: UUID) {
        waypoints.removeAll { $0.id == id }
        edges.removeAll { $0.connects(id) }
        tourPath?.orderedWaypointIDs.removeAll { $0 == id }
        buildIndices()
    }

    mutating func removeEdge(_ id: UUID) {
        edges.removeAll { $0.id == id }
        buildIndices()
    }

    mutating func addImageAnchorRecord(_ record: ImageAnchorRecord) {
        // Replace existing record for the same image name, or append
        if let idx = imageAnchorRecords.firstIndex(where: { $0.imageName == record.imageName }) {
            imageAnchorRecords[idx] = record
        } else {
            imageAnchorRecords.append(record)
        }
    }

    mutating func removeImageAnchorRecord(named imageName: String) {
        imageAnchorRecords.removeAll { $0.imageName == imageName }
    }

    mutating func updateWaypoint(_ updated: Waypoint) {
        guard let idx = waypoints.firstIndex(where: { $0.id == updated.id }) else { return }
        waypoints[idx] = updated
        // Recalculate weights for connected edges
        for i in edges.indices {
            if edges[i].fromID == updated.id, let other = getWaypoint(byID: edges[i].toID) {
                edges[i].weight = updated.distance(to: other)
            } else if edges[i].toID == updated.id, let other = getWaypoint(byID: edges[i].fromID) {
                edges[i].weight = other.distance(to: updated)
            }
        }
        buildIndices()
    }

    // MARK: - Merged Graph Builder

    /// Builds a single unified graph from multiple zone graphs and cross-zone edges.
    /// Used for cross-zone Dijkstra pathfinding.
    static func merged(
        zoneGraphs: [(zoneID: UUID, graph: CampusGraph)],
        crossZoneEdges: [CrossZoneEdge]
    ) -> CampusGraph {
        var allWaypoints: [Waypoint] = []
        var allEdges: [Edge] = []
        var seenWaypoints: Set<UUID> = []
        var seenEdges: Set<UUID> = []

        for (zoneID, graph) in zoneGraphs {
            for var wp in graph.waypoints {
                guard seenWaypoints.insert(wp.id).inserted else { continue }
                if wp.zoneID == nil {
                    wp.zoneID = zoneID
                }
                allWaypoints.append(wp)
            }
            for edge in graph.edges {
                guard seenEdges.insert(edge.id).inserted else { continue }
                allEdges.append(edge)
            }
        }

        for czEdge in crossZoneEdges {
            guard seenEdges.insert(czEdge.id).inserted else { continue }
            let edge = Edge(
                id: czEdge.id,
                fromID: czEdge.fromWaypointID,
                toID: czEdge.toWaypointID,
                weight: czEdge.weight
            )
            allEdges.append(edge)
        }

        var merged = CampusGraph(waypoints: allWaypoints, edges: allEdges)
        merged.buildIndices()
        return merged
    }

    // MARK: - Serialization

    static let jsonEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    var jsonData: Data? {
        try? Self.jsonEncoder.encode(self)
    }

    var jsonString: String {
        guard let data = jsonData,
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }

    static func from(jsonData: Data) -> CampusGraph? {
        let decoder = JSONDecoder()
        var graph = try? decoder.decode(CampusGraph.self, from: jsonData)
        graph?.buildIndices()
        return graph
    }

    static func from(bundleResource name: String) -> CampusGraph? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return from(jsonData: data)
    }
}
