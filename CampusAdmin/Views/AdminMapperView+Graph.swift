//
//  AdminMapperView+Graph.swift
//  CampusAdmin
//
//  Graph sheet and graph data views
//

import SwiftUI

extension AdminMapperView {

// MARK: - Graph Sheet
    var graphSheet: some View {

        NavigationStack {

            VStack(spacing: 0) {

                Picker("Tab", selection: $graphTab) {

                    Text("Waypoints (\(adminManager.waypointCount))").tag(0)

                    Text("Edges (\(adminManager.edgeCount))").tag(1)

                    Text("Validation").tag(2)

                }

                .pickerStyle(.segmented)

                .padding()

                switch graphTab {

                case 0: waypointsList

                case 1: edgesList

                default: validationView

                }

            }

            .navigationTitle("Graph")

            .navigationBarTitleDisplayMode(.inline)

            .toolbar {

                ToolbarItem(placement: .topBarTrailing) {

                    Button("Done") { showGraphSheet = false }

                }

            }

        }

    }

// MARK: - Waypoints List

    var waypointsList: some View {

        List {

            ForEach(adminManager.graph.waypoints) { wp in

                HStack {

                    Image(systemName: wp.isLocation ? "mappin.circle.fill" : "smallcircle.filled.circle")

                        .foregroundStyle(wp.isLocation ? .blue : .orange)

                    VStack(alignment: .leading) {

                        Text(wp.label)

                            .font(.body)

                        Text(String(format: "(%.2f, %.2f, %.2f)", wp.x, wp.y, wp.z))

                            .font(.caption2)

                            .foregroundStyle(.secondary)

                    }

                    Spacer()

                    // Edge count for this waypoint

                    let edgeCount = adminManager.graph.edges(for: wp.id).count

                    Text("\(edgeCount) edges")

                        .font(.caption2)

                        .foregroundStyle(.secondary)

                    Text(wp.type.rawValue)

                        .font(.caption2)

                        .padding(.horizontal, 6)

                        .padding(.vertical, 2)

                        .background(wp.isLocation ? Color.blue.opacity(0.2) : Color.orange.opacity(0.2))

                        .clipShape(Capsule())

                }

            }

            .onDelete { indexSet in

                for index in indexSet {

                    adminManager.removeWaypoint(adminManager.graph.waypoints[index].id)

                }

            }

        }

    }

// MARK: - Edges List

    var edgesList: some View {

        List {

            ForEach(adminManager.graph.edges) { edge in

                let fromLabel = adminManager.graph.getWaypoint(byID: edge.fromID)?.label ?? "?"

                let toLabel = adminManager.graph.getWaypoint(byID: edge.toID)?.label ?? "?"

                HStack {

                    Image(systemName: "line.diagonal")

                        .foregroundStyle(.green)

                    Text("\(fromLabel) → \(toLabel)")

                        .font(.body)

                    Spacer()

                    Text(String(format: "%.2fm", edge.weight))

                        .font(.caption)

                        .foregroundStyle(.secondary)

                }

            }

            .onDelete { indexSet in

                for index in indexSet {

                    adminManager.removeEdge(adminManager.graph.edges[index].id)

                }

            }

        }

    }

// MARK: - Validation View

    var validationView: some View {

        List {

            Section("Connectivity") {

                HStack {

                    Text("Fully connected")

                    Spacer()

                    Image(systemName: adminManager.isGraphConnected ? "checkmark.circle.fill" : "xmark.circle.fill")

                        .foregroundStyle(adminManager.isGraphConnected ? .green : .red)

                }

                HStack {

                    Text("Connected components")

                    Spacer()

                    Text("\(adminManager.componentCount)")

                        .foregroundStyle(adminManager.componentCount <= 1 ? Color.primary : Color.orange)

                }

            }

            Section("Waypoints") {

                HStack {

                    Text("Total")

                    Spacer()

                    Text("\(adminManager.waypointCount)")

                }

                HStack {

                    Text("Locations")

                    Spacer()

                    Text("\(adminManager.graph.locationWaypoints.count)")

                }

                HStack {

                    Text("Anchors")

                    Spacer()

                    Text("\(adminManager.graph.anchorWaypoints.count)")

                }

                HStack {

                    Text("Orphaned (no edges)")

                    Spacer()

                    Text("\(adminManager.orphanCount)")

                        .foregroundStyle(adminManager.orphanCount == 0 ? Color.primary : Color.orange)

                }

            }

            Section("Edges") {

                HStack {

                    Text("Total")

                    Spacer()

                    Text("\(adminManager.edgeCount)")

                }

            }

        }

    }

}

#Preview("Graph sheet and graph data views") {
    AdminMapperView()
}
