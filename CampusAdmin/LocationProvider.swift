// LocationProvider: minimal @Observable CoreLocation wrapper for CampusAdmin.
// Mirrors the GlimpseGU provider (the two apps deliberately re-implement shared
// concepts rather than sharing code). Today it feeds the DEBUG-only GPSDebugBadge so
// the operator can judge GPS accuracy while mapping — the same signal that will gate
// per-marker geo-tag capture in Phase 2 of the GPS/AR fusion plan.
//
// Requests When-In-Use only. Invalid sensor readings are kept raw (negative
// sentinels), never coerced to 0 — course is < 0 while standing still.

import CoreLocation
import Observation

@Observable
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    var authStatus: CLAuthorizationStatus = .notDetermined
    var lat = Double.nan
    var lon = Double.nan
    var hAcc = -1.0
    var speed = -1.0
    var course = -1.0
    var courseAcc = -1.0
    var trueHeading = -1.0
    var headingAcc = -1.0
    var lastFixAt: Date?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .fitness
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            manager.startUpdatingHeading()
        }
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    var isMoving: Bool { speed >= 1.0 && course >= 0 }

    /// True once the user has granted When-In-Use (or Always) location access.
    var isAuthorized: Bool {
        authStatus == .authorizedWhenInUse || authStatus == .authorizedAlways
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        authStatus = m.authorizationStatus
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        lat = l.coordinate.latitude
        lon = l.coordinate.longitude
        hAcc = l.horizontalAccuracy
        speed = l.speed
        course = l.course
        courseAcc = l.courseAccuracy
        lastFixAt = l.timestamp
    }

    func locationManager(_ m: CLLocationManager, didUpdateHeading h: CLHeading) {
        trueHeading = h.trueHeading
        headingAcc = h.headingAccuracy
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        // Keep running; a transient failure must not tear down AR mapping.
    }
}
