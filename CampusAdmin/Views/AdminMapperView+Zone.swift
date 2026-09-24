//
//  AdminMapperView+Zone.swift
//  CampusAdmin
//
//  Zone sheet
//

import SwiftUI

extension AdminMapperView {

// MARK: - Zone Sheet
    var zoneSheet: some View {

        NavigationStack {

            List {

                Section("Zones (\(adminManager.zoneManifest.zones.count))") {

                    ForEach(adminManager.zoneManifest.zones) { zone in

                        Button {

                            adminManager.switchZone(zone)

                            showZoneSheet = false

                        } label: {

                            HStack {

                                Image(systemName: zone.id == adminManager.currentZone?.id ? "checkmark.circle.fill" : "circle")

                                    .foregroundStyle(zone.id == adminManager.currentZone?.id ? .blue : .secondary)

                                VStack(alignment: .leading) {

                                    Text(zone.name)

                                        .font(.body)

                                        .foregroundStyle(.primary)

                                    Text("\(zone.referenceImageNames.count) reference images")

                                        .font(.caption2)

                                        .foregroundStyle(.secondary)

                                    if !zone.referenceImageNames.isEmpty {

                                        Text(zone.referenceImageNames.joined(separator: ", "))

                                            .font(.caption2)

                                            .foregroundStyle(.tertiary)

                                    }

                                }

                                Spacer()

                                if zone.id == adminManager.currentZone?.id {

                                    Text("Active")

                                        .font(.caption2)

                                        .foregroundStyle(.blue)

                                }

                            }

                        }

                        .swipeActions(edge: .trailing) {

                            Button(role: .destructive) {

                                zoneToDelete = zone

                                showDeleteZoneConfirm = true

                            } label: {

                                Label("Delete", systemImage: "trash")

                            }

                        }

                    }

                    if adminManager.zoneManifest.zones.isEmpty {

                        Text("No zones yet — create one to start mapping.")

                            .foregroundStyle(.secondary)

                    }

                }

                Section("Cross-Zone Links (\(adminManager.zoneManifest.crossZoneEdges.count))") {

                    Button {

                        showZoneSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {

                            showLinkZonesSheet = true

                        }

                    } label: {

                        Label("Link Zones", systemImage: "arrow.triangle.swap")

                    }

                    .disabled(adminManager.zoneManifest.zones.count < 2)

                }

                Section {

                    Button {

                        showZoneSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {

                            showNewLocationAlert = true

                        }

                    } label: {

                        Label("Start New Location", systemImage: "location.north.line")

                    }

                    Button {

                        showZoneSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {

                            showNewZoneAlert = true

                        }

                    } label: {

                        Label("New Zone", systemImage: "plus.circle.fill")

                    }

                }

            }

            .navigationTitle("Zones")

            .navigationBarTitleDisplayMode(.inline)

            .toolbar {

                ToolbarItem(placement: .topBarTrailing) {

                    Button("Done") { showZoneSheet = false }

                }

            }

            .alert("Delete Zone?", isPresented: $showDeleteZoneConfirm) {

                Button("Delete", role: .destructive) {

                    if let zone = zoneToDelete {

                        adminManager.deleteZone(zone.id)

                    }

                    zoneToDelete = nil

                }

                Button("Cancel", role: .cancel) { zoneToDelete = nil }

            } message: {

                Text("This will delete all data for \"\(zoneToDelete?.name ?? "")\" including its world map and graph.")

            }

        }

    }

}

#Preview("Zone sheet") {
    AdminMapperView()
}
