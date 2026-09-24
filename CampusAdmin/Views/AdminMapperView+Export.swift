//
//  AdminMapperView+Export.swift
//  CampusAdmin
//
//  Export sheet
//

import SwiftUI

extension AdminMapperView {

// MARK: - Export Sheet

    var exportSheet: some View {

        NavigationStack {

            List {

                Section("Zone Bundle") {

                    if let url = adminManager.exportZoneBundle() {

                        ShareLink(item: url) {

                            Label("Share All Zones", systemImage: "folder")

                        }

                    }

                    HStack {

                        Text("Zones")

                        Spacer()

                        Text("\(adminManager.zoneManifest.zones.count)")

                            .foregroundStyle(.secondary)

                    }

                }

                Section("Current Zone: \(adminManager.currentZone?.name ?? "None")") {

                    if let url = adminManager.exportGraphFile() {

                        ShareLink(item: url) {

                            Label("Share graph.json", systemImage: "doc")

                        }

                    }

                    HStack {

                        Text("Waypoints")

                        Spacer()

                        Text("\(adminManager.waypointCount)")

                            .foregroundStyle(.secondary)

                    }

                    HStack {

                        Text("Edges")

                        Spacer()

                        Text("\(adminManager.edgeCount)")

                            .foregroundStyle(.secondary)

                    }

                }

                Section("World Map") {

                    if let url = adminManager.exportWorldMapFile() {

                        ShareLink(item: url) {

                            Label("Share map.worldmap", systemImage: "globe")

                        }

                    } else {

                        Label("No world map saved yet", systemImage: "globe")

                            .foregroundStyle(.secondary)

                    }

                }

                Section {

                    Text("Export the zone bundle folder with its graphs, world maps, and manifest for use by a navigation app.")

                        .font(.caption)

                        .foregroundStyle(.secondary)

                }

            }

            .navigationTitle("Export")

            .navigationBarTitleDisplayMode(.inline)

            .toolbar {

                ToolbarItem(placement: .topBarTrailing) {

                    Button("Done") { showExportSheet = false }

                }

            }

        }

    }

}

#Preview("Export sheet") {
    AdminMapperView()
}
