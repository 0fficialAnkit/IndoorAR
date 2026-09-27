//
//  AdminMapperView+Advanced.swift
//  CampusAdmin
//
//  Advanced tools sheet
//

import SwiftUI

extension AdminMapperView {

// MARK: - Advanced

    var advancedSheet: some View {

        NavigationStack {

            List {

                Section("Graph") {

                    Button {

                        showAdvancedSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showGraphSheet = true

                        }

                    } label: {

                        HStack {

                            Label("Graph Details", systemImage: "point.3.connected.trianglepath.dotted")

                            Spacer()

                            Text("\(adminManager.waypointCount)W / \(adminManager.edgeCount)E")

                                .foregroundStyle(.secondary)

                        }

                    }

                    HStack {

                        Label(

                            "Connectivity",

                            systemImage: adminManager.isGraphConnected

                            ? "checkmark.circle.fill"

                            : "exclamationmark.triangle.fill"

                        )

                        Spacer()

                        Text(adminManager.isGraphConnected ? "Connected" : "Needs attention")

                            .foregroundStyle(adminManager.isGraphConnected ? .green : .orange)

                    }

                }

                Section("JSON") {

                    Button {

                        showAdvancedSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showJSONSheet = true

                        }

                    } label: {

                        Label("Graph JSON", systemImage: "doc.text")

                    }

                }

                Section("GPS & Diagnostics") {

                    Toggle(isOn: $showGPSDebugBadge) {

                        Label("GPS Debug Overlay", systemImage: "location.north.line")

                    }

                }

                Section("Data") {

                    Button(role: .destructive) {

                        showAdvancedSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showClearConfirm = true

                        }

                    } label: {

                        Label("Clear All Data", systemImage: "trash")

                    }

                }

            }

            .navigationTitle("Advanced")

            .navigationBarTitleDisplayMode(.inline)

        }

    }

}

#Preview("Advanced tools sheet") {
    AdminMapperView()
}
