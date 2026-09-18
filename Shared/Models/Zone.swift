//
//  Zone.swift
//  Shared
//

import Foundation

/// How a zone bootstraps an AR coordinate frame at session start.
/// Mirrors GlimpseGU's `LocalizationMode` exactly — the on-disk key
/// (`localizationMode`) and raw values (`worldMap`/`imageAnchorOnly`) are part of
/// the shared data contract and must match so GlimpseGU reads authored zones.
enum LocalizationMode: String, Codable, Hashable {
    /// Default. The saved world map is loaded and ARKit relocalizes against it;
    /// image anchors then provide drift correction.
    case worldMap
    /// Skip the world map entirely. Localization is bootstrapped purely by the
    /// first detected image anchor. Intended for outdoor zones where the saved
    /// world map is unreliable (variable lighting, foliage, transient features).
    case imageAnchorOnly
}

struct Zone: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var referenceImageNames: [String]
    var localizationMode: LocalizationMode
    /// Optional WGS84 geofence centroid + radius (metres), used by the consumer app
    /// (GlimpseGU) only to *pre-select* this zone from a coarse GPS fix before any
    /// marker is seen (Role 1). Authored here in CampusAdmin. All three nil ⇒ the zone
    /// opts out of GPS pre-selection and behaves as before. GPS never moves the scene.
    /// Keys must stay byte-identical to GlimpseGU's Zone.
    var latitude: Double?
    var longitude: Double?
    var geofenceRadius: Double?

    /// True when this zone carries enough geo data to be GPS-preselected.
    var hasGeofence: Bool { latitude != nil && longitude != nil && geofenceRadius != nil }

    init(
        id: UUID = UUID(),
        name: String,
        referenceImageNames: [String] = [],
        localizationMode: LocalizationMode = .worldMap,
        latitude: Double? = nil,
        longitude: Double? = nil,
        geofenceRadius: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.referenceImageNames = referenceImageNames
        self.localizationMode = localizationMode
        self.latitude = latitude
        self.longitude = longitude
        self.geofenceRadius = geofenceRadius
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, referenceImageNames, localizationMode
        case latitude, longitude, geofenceRadius
    }

    // Decodes a Zone, defaulting `localizationMode` to `.worldMap` and leaving the
    // geofence nil when those keys are absent so older manifests keep working.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.referenceImageNames = try c.decodeIfPresent([String].self, forKey: .referenceImageNames) ?? []
        self.localizationMode = try c.decodeIfPresent(LocalizationMode.self, forKey: .localizationMode) ?? .worldMap
        self.latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        self.longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        self.geofenceRadius = try c.decodeIfPresent(Double.self, forKey: .geofenceRadius)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(referenceImageNames, forKey: .referenceImageNames)
        try c.encode(localizationMode, forKey: .localizationMode)
        try c.encodeIfPresent(latitude, forKey: .latitude)
        try c.encodeIfPresent(longitude, forKey: .longitude)
        try c.encodeIfPresent(geofenceRadius, forKey: .geofenceRadius)
    }
}

struct CrossZoneEdge: Identifiable, Codable, Hashable {
    let id: UUID
    let fromWaypointID: UUID
    let fromZoneID: UUID
    let toWaypointID: UUID
    let toZoneID: UUID
    var weight: Double
    /// User-facing name for this gateway pair (e.g., "Stairs (4th↔5th floor)").
    /// Shown in the destination list instead of individual gateway labels.
    var displayName: String?

    init(
        id: UUID = UUID(),
        fromWaypointID: UUID,
        fromZoneID: UUID,
        toWaypointID: UUID,
        toZoneID: UUID,
        weight: Double,
        displayName: String? = nil
    ) {
        self.id = id
        self.fromWaypointID = fromWaypointID
        self.fromZoneID = fromZoneID
        self.toWaypointID = toWaypointID
        self.toZoneID = toZoneID
        self.weight = weight
        self.displayName = displayName
    }
}

struct ZoneManifest: Codable {
    var zones: [Zone]
    var crossZoneEdges: [CrossZoneEdge]

    init(zones: [Zone] = [], crossZoneEdges: [CrossZoneEdge] = []) {
        self.zones = zones
        self.crossZoneEdges = crossZoneEdges
    }

    // MARK: - Lookups

    func zone(byID id: UUID) -> Zone? {
        zones.first { $0.id == id }
    }

    /// Finds the zone that owns a given reference image name.
    func zone(forImageNamed imageName: String) -> Zone? {
        zones.first { $0.referenceImageNames.contains(imageName) }
    }

    // MARK: - Mutations

    mutating func addZone(_ zone: Zone) {
        zones.append(zone)
    }

    mutating func removeZone(_ id: UUID) {
        zones.removeAll { $0.id == id }
        crossZoneEdges.removeAll { $0.fromZoneID == id || $0.toZoneID == id }
    }

    mutating func updateZone(_ updated: Zone) {
        guard let idx = zones.firstIndex(where: { $0.id == updated.id }) else { return }
        zones[idx] = updated
    }

    mutating func addImageName(_ imageName: String, toZone zoneID: UUID) {
        guard let idx = zones.firstIndex(where: { $0.id == zoneID }) else { return }
        if !zones[idx].referenceImageNames.contains(imageName) {
            zones[idx].referenceImageNames.append(imageName)
        }
    }

    // MARK: - Cross-Zone Edge Mutations

    mutating func addCrossZoneEdge(_ edge: CrossZoneEdge) {
        crossZoneEdges.append(edge)
    }

    mutating func removeCrossZoneEdge(_ id: UUID) {
        crossZoneEdges.removeAll { $0.id == id }
    }

    /// Returns cross-zone edges involving a given zone.
    func crossZoneEdges(for zoneID: UUID) -> [CrossZoneEdge] {
        crossZoneEdges.filter { $0.fromZoneID == zoneID || $0.toZoneID == zoneID }
    }

    /// Equirectangular (tangent-plane) distance in metres — accurate to well under a
    /// metre at campus scale (matches GlimpseGU's `ZoneManifest.geoDistanceMeters`).
    static func geoDistanceMeters(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let metresPerDegLat = 111_320.0
        let midLatRad = ((lat1 + lat2) / 2) * .pi / 180
        let dx = (lon2 - lon1) * metresPerDegLat * cos(midLatRad)
        let dy = (lat2 - lat1) * metresPerDegLat
        return (dx * dx + dy * dy).squareRoot()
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

    static func from(jsonData: Data) -> ZoneManifest? {
        let decoder = JSONDecoder()
        return try? decoder.decode(ZoneManifest.self, from: jsonData)
    }
}
