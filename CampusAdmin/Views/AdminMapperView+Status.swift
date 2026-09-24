//
//  AdminMapperView+Status.swift
//  CampusAdmin
//
//  Compact status bar
//

import SwiftUI

extension AdminMapperView {

// MARK: - Compact Status

    var compactStatusBar: some View {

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

    var statusSummary: String {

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

    var qualityColor: Color {

        switch adminManager.session.mappingQuality {

        case .notAvailable: .red

        case .limited: .orange

        case .extending: .yellow

        case .mapped: .green

        }

    }

}

#Preview("Compact status bar") {
    AdminMapperView()
}
