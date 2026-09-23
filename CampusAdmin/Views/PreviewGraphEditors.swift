import SwiftUI

struct PreviewWaypointEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Waypoint
    let onSave: (Waypoint) -> Void

    init(waypoint: Waypoint, onSave: @escaping (Waypoint) -> Void) {
        _draft = State(initialValue: waypoint)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Node") {
                    TextField("Label", text: $draft.label)
                    Picker("Type", selection: $draft.type) {
                        ForEach(WaypointType.allCases, id: \.self) { type in
                            Text(type.rawValue.capitalized).tag(type)
                        }
                    }
                    TextField("Description", text: Binding(
                        get: { draft.description ?? "" },
                        set: { draft.description = $0.isEmpty ? nil : $0 }
                    ))
                }
                Section {
                    TextField("X", value: $draft.x, format: .number.precision(.fractionLength(2)))
                        .keyboardType(.decimalPad)
                    TextField("Height Y", value: $draft.y, format: .number.precision(.fractionLength(2)))
                        .keyboardType(.decimalPad)
                    TextField("Z", value: $draft.z, format: .number.precision(.fractionLength(2)))
                        .keyboardType(.decimalPad)
                } header: {
                    Text("Position in zone (metres)")
                } footer: {
                    Text("Moving a node recalculates the lengths of its connected edges.")
                }
            }
            .navigationTitle("Edit Node")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        draft.label = draft.label.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(draft.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              !draft.x.isFinite || !draft.y.isFinite || !draft.z.isFinite)
                }
            }
        }
    }
}

struct PreviewEdgeEditor: View {
    @Environment(\.dismiss) private var dismiss
    let edge: Edge
    let graph: CampusGraph
    let onSave: (Edge) -> Void
    @State private var fromID: UUID
    @State private var toID: UUID
    @State private var weight: Double

    init(edge: Edge, graph: CampusGraph, onSave: @escaping (Edge) -> Void) {
        self.edge = edge
        self.graph = graph
        self.onSave = onSave
        _fromID = State(initialValue: edge.fromID)
        _toID = State(initialValue: edge.toID)
        _weight = State(initialValue: edge.weight)
    }

    private var isValid: Bool {
        fromID != toID && weight.isFinite && weight > 0 &&
        graph.waypoints.contains(where: { $0.id == fromID }) &&
        graph.waypoints.contains(where: { $0.id == toID }) &&
        !graph.edges.contains {
            $0.id != edge.id &&
            (($0.fromID == fromID && $0.toID == toID) || ($0.fromID == toID && $0.toID == fromID))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    Picker("From", selection: $fromID) {
                        ForEach(graph.waypoints) { node in Text(node.label).tag(node.id) }
                    }
                    Picker("To", selection: $toID) {
                        ForEach(graph.waypoints) { node in Text(node.label).tag(node.id) }
                    }
                }
                Section {
                    TextField("Distance (m)", value: $weight, format: .number.precision(.fractionLength(2)))
                        .keyboardType(.decimalPad)
                    Button("Use straight-line distance") {
                        if let from = graph.getWaypoint(byID: fromID), let to = graph.getWaypoint(byID: toID) {
                            weight = from.distance(to: to)
                        }
                    }
                } header: {
                    Text("Route cost")
                } footer: {
                    Text("A manual distance can account for a route that is longer than the straight line.")
                }
            }
            .navigationTitle("Edit Edge")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        onSave(Edge(id: edge.id, fromID: fromID, toID: toID, weight: weight))
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
    }
}
