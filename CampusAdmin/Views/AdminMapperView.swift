//
//  AdminMapperView.swift
//  CampusAdmin
//
//  Main coordinator for the AR mapping admin screen.
//

import SwiftUI
import UniformTypeIdentifiers

enum AdminScreenMode: String, CaseIterable {

    case map = "Map"

    case preview = "Preview"

}

struct AdminMapperView: View {

    // MARK: - Layout Constants

    // Change these values to adjust the floating glass tab bar.

    enum Layout {

        static let bottomBarBottomPadding: CGFloat = 8

        static let toolsButtonSize: CGFloat = 54

        static let topHorizontalPadding: CGFloat = 16

    }

    @Environment(\.scenePhase) private var scenePhase

    @Environment(\.dismiss) var dismiss

    @State var adminManager = AdminARManager()

    @State var showGraphSheet = false

    @State var showJSONSheet = false

    @State var showTourSheet = false

    @State var showExportSheet = false

    @State var showClearConfirm = false

    @State var showZoneSheet = false

    @State var showNewZoneAlert = false

    @State var newZoneName = ""

    @State var showNewLocationAlert = false

    @State var newLocationName = ""

    @State var locationNameInput = ""

    @State var showLinkZonesSheet = false

    @State var showImportConfirm = false

    @State var showFileImporter = false

    @State var pendingImportURL: URL?

    @State var showMoreSheet = false

    @State var showToolsSheet = false

    @State var showRecordingSheet = false

    @State var showAdvancedSheet = false

    @State var isFocusedMode = false

    @State var screenMode: AdminScreenMode = .map

    @AppStorage("showGPSDebugBadge") var showGPSDebugBadge = false


    // UI state shared by the separated UI extensions.
    @State var graphTab = 0
    @State var zoneToDelete: Zone?
    @State var showDeleteZoneConfirm = false


    var body: some View {

        ZStack {

            ARContainerView(sessionManager: adminManager.session)

                .ignoresSafeArea()

            if screenMode == .preview {
                AdminGraphPreviewView(adminManager: adminManager)
                    .background(.regularMaterial)
                    .ignoresSafeArea(edges: .bottom)
                    .safeAreaPadding(.top, 64)
            }
            VStack(spacing: 0) {

                Picker("Workspace", selection: $screenMode) {

                    ForEach(AdminScreenMode.allCases, id: \.self) { mode in

                        Text(mode.rawValue).tag(mode)

                    }

                }

                .pickerStyle(.segmented)

                .padding(.horizontal, 16)

                .padding(.top, 8)

                .onChange(of: screenMode) { _, mode in

                    if mode == .preview {

                        if adminManager.isRecordingPath { adminManager.stopPathRecording() }

                        adminManager.cancelEdgeSelection()

                        showToolsSheet = false

                    }

                }

                if screenMode == .map { compactStatusBar }

                Spacer(minLength: 0)

            }

            if showGPSDebugBadge {
                VStack {
                    HStack {
                        GPSDebugBadge()
                            .padding(.leading, 16)
                            .padding(.top, 110)
                        Spacer()
                    }
                    Spacer()
                }
                .allowsHitTesting(false)
            }

        }

        .safeAreaInset(edge: .bottom, spacing: 0) {

            if screenMode == .map { mainControls }

        }

        .fullScreenCover(isPresented: $showMoreSheet) {

            moreSheet

        }

        .sheet(isPresented: $showRecordingSheet) {

            recordingSheet

                .presentationDetents([.medium])

                .presentationDragIndicator(.visible)

        }

        .sheet(isPresented: $showAdvancedSheet) {

            advancedSheet

                .presentationDetents([.medium, .large])

                .presentationDragIndicator(.visible)

        }

        .sheet(isPresented: $showGraphSheet) {

            graphSheet

        }

        .sheet(isPresented: $showJSONSheet) {

            jsonSheet

        }

        .sheet(isPresented: $showTourSheet) {

            TourPathEditorView(adminManager: adminManager)

        }

        .sheet(isPresented: $showExportSheet) {

            exportSheet

        }

        .fullScreenCover(isPresented: $showZoneSheet) {

            zoneSheet

        }

        .sheet(isPresented: $showLinkZonesSheet) {

            LinkZonesView(adminManager: adminManager)

        }

        .alert("New Zone", isPresented: $showNewZoneAlert) {

            TextField("Zone name", text: $newZoneName)

            Button("Create Indoor") {

                let name = newZoneName.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !name.isEmpty else { return }

                adminManager.createZone(name: name, localizationMode: .worldMap)

                newZoneName = ""

            }

            Button("Create Outdoor") {

                let name = newZoneName.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !name.isEmpty else { return }

                adminManager.createZone(name: name, localizationMode: .imageAnchorOnly)

                newZoneName = ""

            }

            Button("Cancel", role: .cancel) {

                newZoneName = ""

            }

        } message: {

            Text("Enter a name and select whether this zone is indoor (world map) or outdoor (marker bootstrap).")

        }

        .alert("Clear All Data?", isPresented: $showClearConfirm) {

            Button("Clear", role: .destructive) {

                adminManager.clearAll()

            }

            Button("Cancel", role: .cancel) { }

        } message: {

            Text("This will delete all zones, waypoints, edges, and saved world maps.")

        }

        .alert("Start New Location", isPresented: $showNewLocationAlert) {

            TextField("Location name", text: $newLocationName)

            Button("Start Indoor") {

                let name = newLocationName.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !name.isEmpty else { return }

                adminManager.startNewLocation(name: name, localizationMode: .worldMap)

                newLocationName = ""

            }

            Button("Start Outdoor") {

                let name = newLocationName.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !name.isEmpty else { return }

                adminManager.startNewLocation(name: name, localizationMode: .imageAnchorOnly)

                newLocationName = ""

            }

            Button("Cancel", role: .cancel) { newLocationName = "" }

        } message: {

            Text("Creates a separate zone (indoor or outdoor) and starts a fresh AR mapping session.")

        }

        .alert(adminManager.pendingPlaceType == .gateway ? "Name Gateway" : "Name Location", isPresented: $adminManager.showNamePrompt) {

            TextField(adminManager.pendingDefaultLabel.isEmpty ? "Location name" : adminManager.pendingDefaultLabel, text: $locationNameInput)

            Button("Place") {

                adminManager.confirmPlacePendingLocation(name: locationNameInput)

                locationNameInput = ""

            }

            Button("Cancel", role: .cancel) {

                adminManager.cancelPendingLocation()

                locationNameInput = ""

            }

        } message: {

            Text(adminManager.pendingDefaultLabel.isEmpty
                 ? "Enter a name for this \(adminManager.pendingPlaceType.rawValue)."
                 : "Enter a name, or leave blank to use '\(adminManager.pendingDefaultLabel)'.")

        }

        .fileImporter(

            isPresented: $showFileImporter,

            allowedContentTypes: [.folder],

            onCompletion: { result in

                if case .success(let url) = result {

                    pendingImportURL = url

                    showImportConfirm = true

                }

            }

        )

        .alert("Import Zone Bundle?", isPresented: $showImportConfirm) {

            Button("Import", role: .destructive) {

                guard let url = pendingImportURL else { return }

                adminManager.importZoneBundle(from: url)

                pendingImportURL = nil

                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {

                    showZoneSheet = true

                }

            }

            Button("Cancel", role: .cancel) {

                pendingImportURL = nil

            }

        } message: {

            Text("This will replace all existing zones, waypoints, edges, and world maps with the imported data.")

        }

        .onChange(of: scenePhase) { _, phase in

            if phase == .background || phase == .inactive {

                adminManager.saveOnBackground()

            }

        }

        .onChange(of: adminManager.session.cameraPosition) {

            if adminManager.isRecordingPath {

                adminManager.recordBreadcrumbTick()

            }

        }

    }
}


#Preview("Admin Mapper") {
    AdminMapperView()
}
