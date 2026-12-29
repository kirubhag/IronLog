import Combine
import CoreLocation
import CoreMotion
import SwiftUI

/// Measures distance with the iPhone alone: GPS outdoors, the motion sensor (pedometer) on indoor runs and walks.
@MainActor
final class PhoneTracker: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Mode { case gps, pedometer }

    @Published private(set) var meters = 0.0
    @Published private(set) var isRunning = false
    @Published private(set) var problem: String?

    private let locationManager = CLLocationManager()
    private let pedometer = CMPedometer()
    private var mode: Mode?
    private var startedAt = Date()
    private var lastLocation: CLLocation?

    /// The kinds the phone can measure. Cycling indoors, swimming, rowing and similar have no phone signal.
    static func mode(for kind: WorkoutKind) -> Mode? {
        switch kind {
        case .outdoorRun, .outdoorWalk, .hiking, .outdoorCycle: .gps
        case .indoorRun, .indoorWalk: CMPedometer.isDistanceAvailable() ? .pedometer : nil
        default: nil
        }
    }

    override init() {
        super.init()
        locationManager.delegate = self
    }

    /// `base` carries distance already recorded when the app was reopened mid-workout.
    func start(kind: WorkoutKind, since: Date, base: Double) {
        stop()
        guard let mode = Self.mode(for: kind) else { return }
        self.mode = mode
        startedAt = since
        meters = base
        lastLocation = nil
        problem = nil
        isRunning = true
        UIApplication.shared.isIdleTimerDisabled = true
        switch mode {
        case .gps: startGPS()
        case .pedometer: startPedometer()
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        locationManager.stopUpdatingLocation()
        pedometer.stopUpdates()
        UIApplication.shared.isIdleTimerDisabled = false
        mode = nil
    }

    // MARK: GPS

    private func startGPS() {
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 5
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        if modes?.contains("location") == true {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
        }
        switch locationManager.authorizationStatus {
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted: fail("Location access is off. Turn it on in Settings › IronLog to track distance.")
        default: locationManager.startUpdatingLocation()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard mode == .gps else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                problem = nil
                locationManager.startUpdatingLocation()
            case .denied, .restricted:
                fail("Location access is off. Turn it on in Settings › IronLog to track distance.")
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in for location in locations { add(location) } }
    }

    private func add(_ location: CLLocation) {
        guard mode == .gps, location.timestamp >= startedAt,
              location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 25 else { return }
        defer { lastLocation = location }
        guard let last = lastLocation else { return }
        let step = location.distance(from: last)
        let seconds = location.timestamp.timeIntervalSince(last.timestamp)
        // Drops GPS jitter while standing still and impossible jumps.
        guard step >= 3, seconds > 0, step / seconds < 25 else { return }
        meters += step
    }

    // MARK: Pedometer

    private func startPedometer() {
        switch CMPedometer.authorizationStatus() {
        case .denied, .restricted:
            fail("Motion & Fitness access is off. Turn it on in Settings › IronLog to track distance.")
            return
        default: break
        }
        // Counts from the workout's start, so steps taken while the app was closed are included.
        pedometer.startUpdates(from: startedAt) { [weak self] data, error in
            let distance = data?.distance?.doubleValue
            let nsError = error as NSError?
            let denied = nsError?.domain == CMErrorDomain && nsError?.code == Int(CMErrorMotionActivityNotAuthorized.rawValue)
            Task { @MainActor in
                if denied { self?.fail("Motion & Fitness access is off. Turn it on in Settings › IronLog to track distance.") }
                if let distance { self?.meters = distance }
            }
        }
    }

    private func fail(_ text: String) {
        problem = text
    }
}
