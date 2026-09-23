import SwiftUI

/// An offline view of one zone's authored graph. The top view uses X/Z;
/// the spatial view tilts the same graph and uses Y for relative height.
struct AdminGraphPreviewView: View {
    var adminManager: AdminARManager

    @State private var selectedZoneID: UUID?
    @State private var graph: CampusGraph?
    @State private var spatial = false
    @State private var yaw = 0.0
    @State private var tilt = 0.8
    @State private var selectedWaypointID: UUID?
    @State private var selectedEdgeID: UUID?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if adminManager.zoneManifest.zones.isEmpty {
                    ContentUnavailableView("No saved zones", systemImage: "map", description: Text("Create and map a zone first."))
                } else {
                    Picker("Zone", selection: $selectedZoneID) {
                        Text("Select a zone").tag(UUID?.none)
                        ForEach(adminManager.zoneManifest.zones) { zone in
                            Text(zone.name).tag(Optional(zone.id))
                        }
                    }
                    .padding(.horizontal)

                    if let graph {
                        Picker("View", selection: $spatial) {
                            Text("Top-down").tag(false)
                            Text("Spatial").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)

                        if graph.waypoints.isEmpty {
                            ContentUnavailableView("Empty graph", systemImage: "point.3.connected.trianglepath.dotted", description: Text("This zone has no saved waypoints."))
                        } else {
                            graphCanvas(graph)
                                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
                                .padding(.horizontal)

                            if spatial {
                                HStack {
                                    Text("Rotate")
                                    Slider(value: $yaw, in: -.pi ... .pi)
                                }
                                .padding(.horizontal)
                                HStack {
                                    Text("Tilt")
                                    Slider(value: $tilt, in: 0.25 ... 1.35)
                                }
                                .padding(.horizontal)
                            }

                            Text("Heights are relative to this zone's AR origin")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            graphDetails(graph)
                        }
                    } else if selectedZoneID != nil {
                        ContentUnavailableView("No saved graph", systemImage: "doc.questionmark", description: Text("Map and save this zone before previewing it."))
                    } else {
                        ContentUnavailableView("Choose a zone", systemImage: "square.stack.3d.up", description: Text("Preview one saved zone at a time."))
                    }
                }
            }
            .navigationTitle("Graph Preview")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            if selectedZoneID == nil { selectedZoneID = adminManager.currentZone?.id }
            loadSelectedZone()
        }
        .onChange(of: selectedZoneID) { _, _ in loadSelectedZone() }
    }

    private func loadSelectedZone() {
        selectedWaypointID = nil
        selectedEdgeID = nil
        guard let selectedZoneID else { graph = nil; return }
        // The active graph may contain edits whose background save has not finished.
        graph = selectedZoneID == adminManager.currentZone?.id
            ? adminManager.graph
            : adminManager.loadGraphForZone(selectedZoneID)
    }

    private func graphCanvas(_ graph: CampusGraph) -> some View {
        GeometryReader { geometry in
            let projection = GraphProjection(graph: graph, size: geometry.size, spatial: spatial, yaw: yaw, tilt: tilt)
            Canvas { context, _ in
                for edge in graph.edges {
                    guard let from = graph.getWaypoint(byID: edge.fromID),
                          let to = graph.getWaypoint(byID: edge.toID) else { continue }
                    var path = Path()
                    path.move(to: projection.point(from))
                    path.addLine(to: projection.point(to))
                    context.stroke(path, with: .color(edge.id == selectedEdgeID ? .orange : .green), lineWidth: edge.id == selectedEdgeID ? 4 : 2)
                }
                for waypoint in graph.waypoints {
                    let point = projection.point(waypoint)
                    let radius: CGFloat = waypoint.id == selectedWaypointID ? 9 : 6
                    let color: Color = waypoint.type == .gateway ? .purple : (waypoint.type == .location ? .blue : .orange)
                    context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
                    if waypoint.type != .anchor {
                        context.draw(Text(waypoint.label).font(.caption2), at: CGPoint(x: point.x, y: point.y - 14), anchor: .bottom)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let nearest = graph.waypoints.min { a, b in
                    distance(projection.point(a), location) < distance(projection.point(b), location)
                }
                if let nearest, distance(projection.point(nearest), location) < 25 {
                    selectedWaypointID = nearest.id
                    selectedEdgeID = nil
                } else {
                    selectedWaypointID = nil
                    selectedEdgeID = graph.edges.min { a, b in
                        edgeDistance(a, location, graph, projection) < edgeDistance(b, location, graph, projection)
                    }.flatMap { edgeDistance($0, location, graph, projection) < 18 ? $0.id : nil }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func graphDetails(_ graph: CampusGraph) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let id = selectedWaypointID, let waypoint = graph.getWaypoint(byID: id) {
                Text(waypoint.label).font(.headline)
                Text("\(waypoint.type.rawValue.capitalized) · height \(waypoint.y, specifier: "%.2f") m · \(graph.edges(for: id).count) edges")
            } else if let id = selectedEdgeID, let edge = graph.edges.first(where: { $0.id == id }) {
                Text("\(graph.getWaypoint(byID: edge.fromID)?.label ?? "?") ↔ \(graph.getWaypoint(byID: edge.toID)?.label ?? "?")").font(.headline)
                Text("Length \(edge.weight, specifier: "%.2f") m")
            } else {
                Text("\(graph.waypoints.count) nodes · \(graph.edges.count) edges")
                Text("Tap a node or edge to inspect it.").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func edgeDistance(_ edge: Edge, _ point: CGPoint, _ graph: CampusGraph, _ projection: GraphProjection) -> CGFloat {
        guard let from = graph.getWaypoint(byID: edge.fromID), let to = graph.getWaypoint(byID: edge.toID) else { return .infinity }
        let a = projection.point(from), b = projection.point(to)
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(a, point) }
        let t = max(0, min(1, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return distance(CGPoint(x: a.x + t * dx, y: a.y + t * dy), point)
    }
}

private struct GraphProjection {
    let size: CGSize
    let spatial: Bool
    let yaw: Double
    let tilt: Double
    let center: CGPoint
    let scale: CGFloat

    init(graph: CampusGraph, size: CGSize, spatial: Bool, yaw: Double, tilt: Double) {
        self.size = size; self.spatial = spatial; self.yaw = yaw; self.tilt = tilt
        let points = graph.waypoints.map { Self.rawPoint($0, spatial: spatial, yaw: yaw, tilt: tilt) }
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        center = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        scale = min((size.width - 60) / max(maxX - minX, 1), (size.height - 60) / max(maxY - minY, 1))
    }

    func point(_ waypoint: Waypoint) -> CGPoint {
        let p = Self.rawPoint(waypoint, spatial: spatial, yaw: yaw, tilt: tilt)
        return CGPoint(x: size.width / 2 + (p.x - center.x) * scale,
                       y: size.height / 2 - (p.y - center.y) * scale)
    }

    private static func rawPoint(_ wp: Waypoint, spatial: Bool, yaw: Double, tilt: Double) -> CGPoint {
        guard spatial else { return CGPoint(x: wp.x, y: wp.z) }
        let horizontal = cos(yaw) * wp.x - sin(yaw) * wp.z
        let depth = sin(yaw) * wp.x + cos(yaw) * wp.z
        return CGPoint(x: horizontal, y: sin(tilt) * depth + cos(tilt) * wp.y)
    }
}
