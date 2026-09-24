//
//  AdminMapperView+Recording.swift
//  CampusAdmin
//
//  Recording sheet
//

import SwiftUI

extension AdminMapperView {

// MARK: - Recording

    var recordingSheet: some View {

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

}

#Preview("Recording sheet") {
    AdminMapperView()
}
