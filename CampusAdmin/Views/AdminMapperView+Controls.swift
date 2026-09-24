//
//  AdminMapperView+Controls.swift
//  CampusAdmin
//
//  Bottom controls, Tools menu and mapping controls
//

import SwiftUI

extension AdminMapperView {

// MARK: - Main Controls

    var mainControls: some View {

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

    var shouldShowUndo: Bool {

        adminManager.mode == .place

        && !adminManager.graph.waypoints.isEmpty

    }

    var toolsControl: some View {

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

    var toolsPanel: some View {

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

        .glassEffect(

            .regular,

            in: RoundedRectangle(cornerRadius: 24)

        )

        .shadow(radius: 18, y: 8)

    }

    var toolMenuDivider: some View {

        Rectangle()

            .fill(Color.primary.opacity(0.08))

            .frame(height: 0.5)

            .padding(.horizontal, 14)

    }

    func toolMenuButton(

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

    func bottomTabButton(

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

}

#Preview("Bottom controls, Tools menu and mapping controls") {
    AdminMapperView()
}
