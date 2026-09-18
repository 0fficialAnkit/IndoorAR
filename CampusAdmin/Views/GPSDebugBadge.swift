// GPSDebugBadge: DEBUG-only overlay showing the live CoreLocation signal (accuracy,
// position, course, compass) so the operator can judge GPS quality while mapping —
// the same signal that will gate per-marker geo-tag capture in the fusion plan.
// Self-owns its LocationProvider so it is fully drop-in and removable.
//
// Colour coding reflects the probe-measured gates: hAcc ≤ 10 m (green) is fusion-grade,
// ≤ 35 m (orange) is coarse zone-select only, worse is red; course is meaningful only
// while walking (course < 0 at rest).

import SwiftUI
import CoreLocation

struct GPSDebugBadge: View {
    @State private var loc = LocationProvider()

    private func fmt(_ v: Double, _ unit: String, dp: Int = 1) -> String {
        v < 0 ? "—" : String(format: "%.\(dp)f%@", v, unit)
    }

    private var authText: String {
        switch loc.authStatus {
        case .notDetermined: return "not asked"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .authorizedWhenInUse: return "when-in-use"
        case .authorizedAlways: return "always"
        @unknown default: return "?"
        }
    }

    private var hAccTint: Color {
        if loc.hAcc < 0 { return .secondary }
        if loc.hAcc <= 10 { return .green }
        if loc.hAcc <= 35 { return .orange }
        return .red
    }

    private var headingTint: Color {
        if loc.headingAcc < 0 { return .red }
        return loc.headingAcc <= 15 ? .green : .orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "location.fill")
                Text("GPS DEBUG")
            }
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(.yellow)

            row("auth", authText,
                tint: (loc.authStatus == .authorizedWhenInUse || loc.authStatus == .authorizedAlways) ? .green : .orange)

            if loc.lat.isNaN {
                Text("waiting for fix…")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else {
                row("hAcc", fmt(loc.hAcc, " m"), tint: hAccTint)
                row("lat/lon", String(format: "%.5f, %.5f", loc.lat, loc.lon))
                row("speed", fmt(loc.speed, " m/s"))
                row("course", loc.course < 0 ? "— (still)" : fmt(loc.course, "°") + "  ±" + fmt(loc.courseAcc, "°"),
                    tint: loc.isMoving ? .green : .secondary)
                row("compass", fmt(loc.trueHeading, "°") + "  ±" + fmt(loc.headingAcc, "°"),
                    tint: headingTint)
            }
        }
        .padding(8)
        .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        .foregroundStyle(.white)
        .accessibilityHidden(true)
        .onAppear { loc.start() }
        .onDisappear { loc.stop() }
    }

    private func row(_ key: String, _ value: String, tint: Color = .white) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 64, alignment: .leading)
            Text(value).foregroundStyle(tint)
        }
        .font(.system(size: 10, weight: .medium, design: .monospaced))
    }
}
