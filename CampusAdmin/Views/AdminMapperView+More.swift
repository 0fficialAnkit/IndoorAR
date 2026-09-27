//
//  AdminMapperView+More.swift
//  CampusAdmin
//
//  More menu
//

import SwiftUI

extension AdminMapperView {

// MARK: - More Menu

    var moreSheet: some View {

        NavigationStack {

            ScrollView {

                VStack(spacing: 14) {

                    HStack(spacing: 14) {

                        Image("AppLogo")

                            .resizable()

                            .scaledToFit()

                            .frame(width: 52, height: 52)

                            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                            .shadow(color: .black.opacity(0.12), radius: 5, x: 0, y: 2)

                        VStack(alignment: .leading, spacing: 3) {

                            Text("Campus Admin")

                                .font(.system(size: 17, weight: .bold))

                                .foregroundStyle(.primary)

                            Text("Indoor & Outdoor AR Navigation")

                                .font(.system(size: 12))

                                .foregroundStyle(.secondary)

                        }

                        Spacer()

                    }

                    .padding(.horizontal, 16)

                    .padding(.vertical, 14)

                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 20))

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

//        .presentationBackground(.white)

//        .presentationBackground(.background)

        .presentationBackground(Color(.systemBackground))

    }

    var recordingStatusText: String {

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

    var recordingStatusView: some View {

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

    func moreSectionTitle(_ title: String) -> some View {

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

    func moreActionRow(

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

}

#Preview("More menu") {
    AdminMapperView()
}
