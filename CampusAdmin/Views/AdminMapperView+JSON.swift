//
//  AdminMapperView+JSON.swift
//  CampusAdmin
//
//  JSON sheet
//

import SwiftUI

extension AdminMapperView {

// MARK: - JSON Sheet

    var jsonSheet: some View {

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

}

#Preview("JSON sheet") {
    AdminMapperView()
}
