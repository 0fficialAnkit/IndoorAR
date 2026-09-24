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
    @State private var zoom = 1.0
    @State private var selectedWaypointID: UUID?
    @State private var selectedEdgeID: UUID?
    @State private var editingWaypoint: Waypoint?
    @State private var editingEdge: Edge?
    @State private var deleteWaypointID: UUID?
    @State private var deleteEdgeID: UUID?
    @State private var saveFailed = false

    var body: some View {
//        NavigationStack {
            VStack(spacing: 12) {
                if adminManager.zoneManifest.zones.isEmpty {
                    ContentUnavailableView("No saved zones", systemImage: "map", description: Text("Create and map a zone first."))
                } else {
                    if let graph {
                        Picker("View", selection: $spatial) {
                            Text("Top-down").tag(false)
                            Text("Spatial").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)

                        HStack {
                            Text("Zoom")
                            Slider(value: $zoom, in: 0.5 ... 3)
                        }
                        .font(.caption)
                        .padding(.horizontal)

                        if graph.waypoints.isEmpty {
                            ContentUnavailableView("Empty graph", systemImage: "point.3.connected.trianglepath.dotted", description: Text("This zone has no saved waypoints."))
                        } else {
                            ZStack(alignment: .topLeading) {

                                graphCanvas(graph)
                                    .background(
                                        Color(uiColor: .secondarySystemBackground),
                                        in: RoundedRectangle(cornerRadius: 16)
                                    )

                                Text(
                                    adminManager.zoneManifest.zones
                                        .first(where: { $0.id == selectedZoneID })?.name
                                    ?? "No Zone"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .glassEffect(.regular, in: Capsule())
                                .padding(14)
                            }
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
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
//            }
        }
        .sheet(item: $editingWaypoint) { waypoint in
            PreviewWaypointEditor(waypoint: waypoint) { updated in
                guard let zoneID = selectedZoneID else { return }
                graph = adminManager.editGraphForZone(zoneID) { $0.updateWaypoint(updated) }
                saveFailed = graph == nil
            }
        }
        .sheet(item: $editingEdge) { edge in
            if let graph {
                PreviewEdgeEditor(edge: edge, graph: graph) { updated in
                    guard let zoneID = selectedZoneID else { return }
                    self.graph = adminManager.editGraphForZone(zoneID) { graph in
                        guard let index = graph.edges.firstIndex(where: { $0.id == updated.id }) else { return }
                        graph.edges[index] = updated
                    }
                    saveFailed = self.graph == nil
                }
            }
        }
        .alert("Delete node?", isPresented: Binding(
            get: { deleteWaypointID != nil }, set: { if !$0 { deleteWaypointID = nil } }
        )) {
            Button("Delete", role: .destructive) {
                guard let zoneID = selectedZoneID, let id = deleteWaypointID else { return }
                graph = adminManager.deleteWaypointForPreview(id, zoneID: zoneID)
                saveFailed = graph == nil
                selectedWaypointID = nil
                deleteWaypointID = nil
            }
            Button("Cancel", role: .cancel) { deleteWaypointID = nil }
        } message: {
            Text("Connected edges, tour stops, and cross-zone links using this node will also be removed.")
        }
        .alert("Delete edge?", isPresented: Binding(
            get: { deleteEdgeID != nil }, set: { if !$0 { deleteEdgeID = nil } }
        )) {
            Button("Delete", role: .destructive) {
                guard let zoneID = selectedZoneID, let id = deleteEdgeID else { return }
                graph = adminManager.editGraphForZone(zoneID) { $0.removeEdge(id) }
                saveFailed = graph == nil
                selectedEdgeID = nil
                deleteEdgeID = nil
            }
            Button("Cancel", role: .cancel) { deleteEdgeID = nil }
        } message: {
            Text("This removes the connection between its two nodes.")
        }
        .alert("Could not save graph", isPresented: $saveFailed) {
            Button("OK", role: .cancel) { loadSelectedZone() }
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
        // The active graph can contain edits made after the last disk read.
        graph = selectedZoneID == adminManager.currentZone?.id
            ? adminManager.graph
            : adminManager.loadGraphForZone(selectedZoneID)
    }

    private func graphCanvas(_ graph: CampusGraph) -> some View {
        GeometryReader { geometry in
            let projection = GraphProjection(graph: graph, size: geometry.size, spatial: spatial, yaw: yaw, tilt: tilt, zoom: zoom)
            Canvas { context, _ in
                for edge in graph.edges {
                    guard let from = graph.getWaypoint(byID: edge.fromID),
                          let to = graph.getWaypoint(byID: edge.toID) else { continue }
                    var path = Path()
                    path.move(to: projection.point(from))
                    path.addLine(to: projection.point(to))
                    context.stroke(path, with: .color(edge.id == selectedEdgeID ? .orange : .green), lineWidth: edge.id == selectedEdgeID ? 4 : 2)
                    let rise = to.y - from.y
                    if abs(rise) >= 0.5 {
                        let a = projection.point(from), b = projection.point(to)
                        context.draw(Text(String(format: "%+.1fm", rise)).font(.caption2).foregroundStyle(.orange),
                                     at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 10))
                    }
                }
                for waypoint in graph.waypoints {
                    let point = projection.point(waypoint)
                    let radius: CGFloat = waypoint.id == selectedWaypointID ? 9 : 6
                    let color: Color = waypoint.type == .gateway ? .purple : (waypoint.type == .location ? .blue : .orange)
                    context.fill(Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)), with: .color(color))
                    if waypoint.type != .anchor {
                        context.draw(Text(waypoint.label).font(.caption2), at: CGPoint(x: point.x, y: point.y - 14), anchor: .bottom)
                    }
                    if abs(waypoint.y) >= 0.5 {
                        context.draw(Text(String(format: "h %+.1fm", waypoint.y)).font(.caption2).foregroundStyle(.secondary),
                                     at: CGPoint(x: point.x, y: point.y + 12), anchor: .top)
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
                HStack {
                    Button("Edit Node") { editingWaypoint = waypoint }
                    Spacer()
                    Button("Delete Node", role: .destructive) { deleteWaypointID = id }
                }
            } else if let id = selectedEdgeID, let edge = graph.edges.first(where: { $0.id == id }) {
                Text("\(graph.getWaypoint(byID: edge.fromID)?.label ?? "?") ↔ \(graph.getWaypoint(byID: edge.toID)?.label ?? "?")").font(.headline)
                Text("Length \(edge.weight, specifier: "%.2f") m")
                let fromHeight = graph.getWaypoint(byID: edge.fromID)?.y ?? 0
                let toHeight = graph.getWaypoint(byID: edge.toID)?.y ?? 0
                Text("Height change \(toHeight - fromHeight, specifier: "%+.2f") m")
                HStack {
                    Button("Edit Edge") { editingEdge = edge }
                    Spacer()
                    Button("Delete Edge", role: .destructive) { deleteEdgeID = id }
                }
            } else {
                Text("\(graph.waypoints.count) nodes · \(graph.edges.count) edges")
                Text(GraphValidator.isFullyConnected(graph) ? "Connected graph" : "Disconnected graph")
                    .foregroundStyle(GraphValidator.isFullyConnected(graph) ? .green : .orange)
            }
            HStack {
                Menu("Nodes") {
                    ForEach(graph.waypoints) { node in
                        Button(node.label) { selectedWaypointID = node.id; selectedEdgeID = nil }
                    }
                }
                Spacer()
                Menu("Edges") {
                    ForEach(graph.edges) { edge in
                        Button("\(graph.getWaypoint(byID: edge.fromID)?.label ?? "?") ↔ \(graph.getWaypoint(byID: edge.toID)?.label ?? "?")") {
                            selectedEdgeID = edge.id; selectedWaypointID = nil
                        }
                    }
                }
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

    init(graph: CampusGraph, size: CGSize, spatial: Bool, yaw: Double, tilt: Double, zoom: Double) {
        self.size = size; self.spatial = spatial; self.yaw = yaw; self.tilt = tilt
        let points = graph.waypoints.map { Self.rawPoint($0, spatial: spatial, yaw: yaw, tilt: tilt) }
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        center = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        scale = min((size.width - 60) / max(maxX - minX, 1), (size.height - 60) / max(maxY - minY, 1)) * CGFloat(zoom)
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
