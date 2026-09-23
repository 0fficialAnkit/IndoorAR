//

//  AdminMapperView.swift

//  CampusAdmin

//

import SwiftUI

import UniformTypeIdentifiers

private enum AdminScreenMode: String, CaseIterable {
    case map = "Map"
    case preview = "Preview"
}

struct AdminMapperView: View {

    // MARK: - Layout Constants

    // Change these values to adjust the floating glass tab bar.

    private enum Layout {

        static let bottomBarBottomPadding: CGFloat = 8
        static let toolsButtonSize: CGFloat = 54

        static let topHorizontalPadding: CGFloat = 16

    }

    @Environment(\.scenePhase) private var scenePhase

    @Environment(\.dismiss) private var dismiss

    @State private var adminManager = AdminARManager()

    @State private var showGraphSheet = false

    @State private var showJSONSheet = false

    @State private var showTourSheet = false

    @State private var showExportSheet = false

    @State private var showClearConfirm = false

    @State private var showZoneSheet = false

    @State private var showNewZoneAlert = false

    @State private var newZoneName = ""
    @State private var showNewLocationAlert = false
    @State private var newLocationName = ""

    @State private var showLinkZonesSheet = false

    @State private var showImportConfirm = false

    @State private var showFileImporter = false

    @State private var pendingImportURL: URL?

    @State private var showMoreSheet = false
    @State private var showToolsSheet = false

    @State private var showRecordingSheet = false

    @State private var showAdvancedSheet = false

    @State private var isFocusedMode = false
    @State private var screenMode: AdminScreenMode = .map

    var body: some View {

        ZStack {

            ARContainerView(sessionManager: adminManager.session)

                .ignoresSafeArea()

            if screenMode == .preview {
                AdminGraphPreviewView(adminManager: adminManager)
                    .background(.regularMaterial)
                    .ignoresSafeArea(edges: .bottom)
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

            Button("Create") {

                let name = newZoneName.trimmingCharacters(in: .whitespacesAndNewlines)

                guard !name.isEmpty else { return }

                adminManager.createZone(name: name)

                newZoneName = ""

            }

            Button("Cancel", role: .cancel) {

                newZoneName = ""

            }

        } message: {

            Text("Enter a name for the new zone.")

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
            Button("Start Mapping") {
                let name = newLocationName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                adminManager.startNewLocation(name: name)
                newLocationName = ""
            }
            Button("Cancel", role: .cancel) { newLocationName = "" }
        } message: {
            Text("Creates a separate zone and starts a fresh AR mapping session.")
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

    // MARK: - Compact Status

    private var compactStatusBar: some View {

        HStack(spacing: 12) {

            Button {

                dismiss()

            } label: {

                Image(systemName: "chevron.left")

                    .font(.system(size: 17, weight: .semibold))

                    .frame(width: 42, height: 42)

                    .contentShape(Circle())

            }

            .buttonStyle(.plain)

            .glassEffect(.regular, in: Circle())

            Spacer(minLength: 0)

            HStack(spacing: 8) {

                Circle()

                    .fill(qualityColor)

                    .frame(width: 7, height: 7)

                VStack(alignment: .leading, spacing: 1) {

                    Text(adminManager.currentZone?.name ?? "No zone selected")

                        .font(.system(size: 13, weight: .semibold))

                        .lineLimit(1)

                    Text(statusSummary)

                        .font(.system(size: 10, weight: .regular))

                        .foregroundStyle(.secondary)

                        .lineLimit(1)

                }

            }

            .padding(.horizontal, 13)

            .padding(.vertical, 8)

            .glassEffect(.regular, in: Capsule())

            Spacer(minLength: 0)

        }

        .padding(.horizontal, Layout.topHorizontalPadding)

        .padding(.top, 10)

        .padding(.bottom, 8)

    }

    private var statusSummary: String {

        let sessionStatus = adminManager.session.status.trimmingCharacters(in: .whitespacesAndNewlines)

        if !sessionStatus.isEmpty {

            return sessionStatus

        }

        switch adminManager.session.mappingQuality {

        case .notAvailable:

            return "Detecting surface…"

        case .limited:

            return "Limited tracking"

        case .extending:

            return "Mapping surface…"

        case .mapped:

            return "Ready"

        }

    }

    private var qualityColor: Color {

        switch adminManager.session.mappingQuality {

        case .notAvailable: .red

        case .limited: .orange

        case .extending: .yellow

        case .mapped: .green

        }

    }

    // MARK: - Main Controls

    private var mainControls: some View {

        HStack(alignment: .bottom, spacing: 12) {

            HStack(spacing: 0) {
                bottomTabButton(
                    title: "Zone",
                    icon: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left",
                    isPrimary: false
                ) {
                    showZoneSheet = true
                }

                bottomTabButton(
                    title: "More",
                    icon: "ellipsis",
                    isPrimary: false
                ) {
                    showMoreSheet = true
                }
            }
            .padding(4)
            .glassEffect(.regular, in: Capsule())
//            .padding(4)
//            .glassEffect(
//                .regular,
//                in: Capsule()
//            )

            Spacer(minLength: 0)

            if shouldShowUndo {

                Button {
                    adminManager.undoLastWaypoint()
                } label: {

                    HStack(spacing: 7) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 15, weight: .semibold))

                        Text("Undo")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 15)
                    .frame(height: 48)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular, in: Capsule())
                .transition(.scale.combined(with: .opacity))
            }

            toolsControl
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, Layout.bottomBarBottomPadding)
        .overlay(alignment: .bottomTrailing) {

            if showToolsSheet {
                toolsPanel
                    .padding(.trailing, 16)
                    .padding(
                        .bottom,
                        Layout.toolsButtonSize
                        + Layout.bottomBarBottomPadding
                        + 12
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(.snappy(duration: 0.25), value: showToolsSheet)
        .animation(.snappy(duration: 0.25), value: shouldShowUndo)
    }

    private var shouldShowUndo: Bool {
        adminManager.mode == .place
        && !adminManager.graph.waypoints.isEmpty
    }

    private var toolsControl: some View {

        Button {
            showToolsSheet.toggle()
        } label: {

            Image(
                systemName: showToolsSheet
                    ? "xmark"
                    : "wrench.and.screwdriver"
            )
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(
                width: Layout.toolsButtonSize,
                height: Layout.toolsButtonSize
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: Circle())
        .accessibilityLabel(
            showToolsSheet
                ? "Close Mapping Tools"
                : "Mapping Tools"
        )
    }

    private var toolsPanel: some View {

        VStack(spacing: 0) {

            toolMenuButton(
                title: "Location",
                icon: "mappin.circle.fill",
                isActive:
                    adminManager.mode == .place
                    && adminManager.selectedType == .location
            ) {
                adminManager.mode = .place
                adminManager.selectedType = .location
                isFocusedMode = true
                showToolsSheet = false
            }

            toolMenuDivider

            toolMenuButton(
                title: "Anchor",
                icon: "pin",
                isActive:
                    adminManager.mode == .place
                    && adminManager.selectedType == .anchor
            ) {
                adminManager.mode = .place
                adminManager.selectedType = .anchor
                isFocusedMode = true
                showToolsSheet = false
            }

            toolMenuDivider

            toolMenuButton(
                title: "Gateway",
                icon: "door.left.hand.open",
                isActive:
                    adminManager.mode == .place
                    && adminManager.selectedType == .gateway
            ) {
                adminManager.mode = .place
                adminManager.selectedType = .gateway
                isFocusedMode = true
                showToolsSheet = false
            }

            toolMenuDivider

            toolMenuButton(
                title: adminManager.isRecordingImage
                    ? "Stop Image"
                    : "Record Image",
                icon: adminManager.isRecordingImage
                    ? "stop.circle.fill"
                    : "camera.viewfinder",
                isActive: adminManager.isRecordingImage
            ) {
                if adminManager.isRecordingImage {
                    adminManager.cancelRecordingImage()
                } else {
                    adminManager.startRecordingImage()
                }
                showToolsSheet = false
            }

            toolMenuDivider

            toolMenuButton(
                title: "Connect",
                icon: "point.3.connected.trianglepath.dotted",
                isActive: adminManager.mode == .connect
            ) {
                adminManager.mode = .connect
                isFocusedMode = true
                showToolsSheet = false
            }

            toolMenuDivider

            toolMenuButton(
                title: adminManager.isRecordingPath
                    ? "Stop Walking"
                    : "Walk / Record Path",
                icon: adminManager.isRecordingPath
                    ? "stop.circle.fill"
                    : "figure.walk",
                isActive: adminManager.isRecordingPath
            ) {
                if adminManager.isRecordingPath {
                    adminManager.stopPathRecording()
                } else {
                    adminManager.mode = .recordPath
                    adminManager.startPathRecording()
                    isFocusedMode = true
                }
                showToolsSheet = false
            }
        }
        .frame(width: 190)
        .background(
            Color.white.opacity(0.92),
            in: RoundedRectangle(cornerRadius: 24)
        )
        .glassEffect(
            .regular,
            in: RoundedRectangle(cornerRadius: 24)
        )
        .shadow(radius: 18, y: 8)
    }

    private var toolMenuDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.5)
            .padding(.horizontal, 14)
    }

    private func toolMenuButton(
        title: String,
        icon: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {

        Button(action: action) {

            HStack(spacing: 13) {

                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(
                        isActive ? Color.blue : Color.primary
                    )
                    .frame(width: 28)

                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(
                        isActive ? Color.blue : Color.primary
                    )

                Spacer()

                if isActive {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.blue)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func bottomTabButton(
        title: String,
        icon: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(
                    .system(
                        size: 18,
                        weight: isPrimary ? .semibold : .medium
                    )
                )
                .foregroundStyle(
                    isPrimary ? Color.blue : Color.primary
                )
                .frame(
                    width: Layout.toolsButtonSize,
                    height: Layout.toolsButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
    // MARK: - More Menu

    private var moreSheet: some View {

        NavigationStack {

            ScrollView {

                VStack(spacing: 14) {

                    // MARK: Main Actions

                    VStack(spacing: 10) {

                        moreActionRow(

                            title: "Save Map",

                            subtitle: "Save the current world map",

                            systemImage: "square.and.arrow.down",

                            tint: .blue,

                            disabled: !adminManager.session.canSaveWorldMap || adminManager.currentZone == nil

                        ) {

                            adminManager.saveWorldMap()

                            showMoreSheet = false

                        }

                        moreActionRow(

                            title: "Import Map",

                            subtitle: "Load an existing map",

                            systemImage: "square.and.arrow.down",

                            tint: .blue

                        ) {

                            showMoreSheet = false

                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                                showFileImporter = true

                            }

                        }

                        moreActionRow(

                            title: "Export Map",

                            subtitle: "Share the current map",

                            systemImage: "square.and.arrow.up",

                            tint: .blue

                        ) {

                            showMoreSheet = false

                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                                showExportSheet = true

                            }

                        }

                    }

                    moreSectionTitle("Recording")

                    moreActionRow(

                        title: "Recording",

                        subtitle: recordingStatusText,

                        systemImage: "camera.viewfinder",

                        tint: .blue,

                        trailing: { recordingStatusView }

                    ) {

                        showMoreSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showRecordingSheet = true

                        }

                    }

                    moreActionRow(

                        title: "Tour Editor",

                        subtitle: "Create and edit walking tours",

                        systemImage: "figure.walk",

                        tint: .blue

                    ) {

                        showMoreSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showTourSheet = true

                        }

                    }

                    moreSectionTitle("Advanced")

                    moreActionRow(

                        title: "Advanced Tools",

                        subtitle: "Graph, JSON and developer tools",

                        systemImage: "slider.horizontal.3",

                        tint: .blue

                    ) {

                        showMoreSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showAdvancedSheet = true

                        }

                    }

                    moreSectionTitle("Danger Zone")

                    moreActionRow(

                        title: "Clear Map Data",

                        subtitle: "Delete zones, waypoints and maps",

                        systemImage: "trash",

                        tint: .red

                    ) {

                        showMoreSheet = false

                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {

                            showClearConfirm = true

                        }

                    }

                }

                .padding(.horizontal, 20)

                .padding(.top, 12)

                .padding(.bottom, 24)

            }

            .scrollIndicators(.hidden)

            .background(.clear)

            .navigationTitle("More")

            .navigationBarTitleDisplayMode(.inline)

            .toolbar {

                ToolbarItem(placement: .topBarTrailing) {

                    Button {

                        showMoreSheet = false

                    } label: {

                        Image(systemName: "xmark")

                            .font(.system(size: 13, weight: .semibold))

                            .frame(width: 32, height: 32)

                    }

                    .buttonStyle(.plain)

//                    .glassEffect(.regular, in: Circle())

                }

            }

        }
        .presentationBackground(.white)

    }

    private var recordingStatusText: String {

        if adminManager.isRecordingImage && adminManager.isRecordingPath {

            return "Image and path recording active"

        }

        if adminManager.isRecordingImage {

            return "Image recording active"

        }

        if adminManager.isRecordingPath {

            return "Path recording active"

        }

        return "Configure recording options"

    }

    @ViewBuilder

    private var recordingStatusView: some View {

        if adminManager.isRecordingImage || adminManager.isRecordingPath {

            HStack(spacing: 5) {

                Circle()

                    .fill(.green)

                    .frame(width: 7, height: 7)

                Text("Active")

                    .font(.system(size: 12, weight: .medium))

                    .foregroundStyle(.green)

            }

        }

    }

    private func moreSectionTitle(_ title: String) -> some View {

        HStack {

            Text(title.uppercased())

                .font(.system(size: 11, weight: .semibold))

                .foregroundStyle(.secondary)

                .tracking(0.6)

            Spacer()

        }

        .padding(.horizontal, 6)

        .padding(.top, 5)

    }

    private func moreActionRow(

        title: String,

        subtitle: String,

        systemImage: String,

        tint: Color,

        disabled: Bool = false,

        @ViewBuilder trailing: () -> some View = { EmptyView() },

        action: @escaping () -> Void

    ) -> some View {

        Button {

            guard !disabled else { return }

            action()

        } label: {

            HStack(spacing: 14) {

                Image(systemName: systemImage)

                    .font(.system(size: 18, weight: .medium))

                    .foregroundStyle(disabled ? .secondary : tint)

                    .frame(width: 42, height: 42)

                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 13))

                VStack(alignment: .leading, spacing: 3) {

                    Text(title)

                        .font(.system(size: 16, weight: .medium))

                        .foregroundStyle(disabled ? .secondary : .primary)

                    Text(subtitle)

                        .font(.system(size: 12))

                        .foregroundStyle(.secondary)

                        .lineLimit(1)

                }

                Spacer(minLength: 8)

                trailing()

                if !disabled {

                    Image(systemName: "chevron.right")

                        .font(.system(size: 11, weight: .semibold))

                        .foregroundStyle(.tertiary)

                }

            }

            .padding(.horizontal, 15)

            .frame(minHeight: 68)

            .contentShape(Rectangle())

            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))

            .opacity(disabled ? 0.55 : 1.0)

        }

        .buttonStyle(.plain)

        .disabled(disabled)

    }

    // MARK: - Recording

    private var recordingSheet: some View {

        NavigationStack {

            List {

                Section("Capture") {

                    Button {

                        if adminManager.isRecordingImage {

                            adminManager.cancelRecordingImage()

                        } else {

                            adminManager.startRecordingImage()

                        }

                    } label: {

                        Label(

                            adminManager.isRecordingImage ? "Cancel Image Recording" : "Record Image",

                            systemImage: adminManager.isRecordingImage ? "xmark.circle" : "camera.viewfinder"

                        )

                    }

                    .disabled(adminManager.currentZone == nil)

                }

                Section("Automation") {

                    Toggle("Auto Record", isOn: Binding(

                        get: { adminManager.autoRecordMarkers },

                        set: { adminManager.autoRecordMarkers = $0 }

                    ))

                    Toggle("Auto Save", isOn: Binding(

                        get: { adminManager.autoSaveEnabled },

                        set: { adminManager.autoSaveEnabled = $0 }

                    ))

                }

                Section("Path") {

                    if adminManager.isRecordingPath {

                        Button(role: .destructive) {

                            adminManager.stopPathRecording()

                        } label: {

                            Label("Stop Walking (\(adminManager.breadcrumbCount))", systemImage: "stop.circle.fill")

                        }

                    } else {

                        Button {

                            adminManager.mode = .recordPath

                            adminManager.startPathRecording()

                        } label: {

                            Label("Start Walking", systemImage: "figure.walk.circle.fill")

                        }

                        .disabled(adminManager.currentZone == nil)

                    }

                }

            }

            .navigationTitle("Recording")

            .navigationBarTitleDisplayMode(.inline)

        }

    }

    // MARK: - Advanced

    private var advancedSheet: some View {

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

    // MARK: - Place Mode Controls

    // MARK: - Record Path Mode Controls

    // MARK: - Connect Mode Controls

    // MARK: - Graph Sheet

    @State private var graphTab = 0

    private var graphSheet: some View {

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

    private var waypointsList: some View {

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

    private var edgesList: some View {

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

    private var validationView: some View {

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

    // MARK: - Export Sheet

    private var exportSheet: some View {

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

                    Text("Share the zone bundle folder to the User app. It contains all zones with their graphs, world maps, and the manifest.")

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

    // MARK: - JSON Sheet

    private var jsonSheet: some View {

        NavigationStack {

            ScrollView {

                Text(adminManager.graph.jsonString)

                    .font(.system(.caption, design: .monospaced))

                    .padding()

                    .frame(maxWidth: .infinity, alignment: .leading)

            }

            .navigationTitle("Graph JSON")

            .navigationBarTitleDisplayMode(.inline)

            .toolbar {

                ToolbarItem(placement: .topBarLeading) {

                    ShareLink(item: adminManager.graph.jsonString)

                }

                ToolbarItem(placement: .topBarTrailing) {

                    Button("Done") { showJSONSheet = false }

                }

            }

        }

    }

    // MARK: - Zone Sheet

    @State private var zoneToDelete: Zone?

    @State private var showDeleteZoneConfirm = false

    private var zoneSheet: some View {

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

#Preview{

    AdminMapperView()

}
