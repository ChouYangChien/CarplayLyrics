import CoreLocation
import Foundation

/// Experimental: continuous location updates keep the app process alive
/// in the background so Live Activity lyrics keep updating while other
/// apps are in front. Uses reduced accuracy to limit battery impact.
final class LocationKeepAlive: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var isRequested = false
    private(set) var isUpdating = false

    var authorizationStatusLabel: String {
        switch manager.authorizationStatus {
        case .authorizedAlways: return "永遠"
        case .authorizedWhenInUse: return "使用期間"
        case .denied: return "已拒絕"
        case .restricted: return "受限制"
        case .notDetermined: return "未授權"
        @unknown default: return "未知"
        }
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = false
    }

    func start() {
        isRequested = true
        switch manager.authorizationStatus {
        case .authorizedAlways:
            if !isUpdating {
                manager.startUpdatingLocation()
                isUpdating = true
            }
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
            if !isUpdating {
                manager.startUpdatingLocation()
                isUpdating = true
            }
        case .notDetermined:
            manager.requestAlwaysAuthorization()
        case .denied, .restricted:
            isUpdating = false
        @unknown default:
            break
        }
    }

    func stop() {
        isRequested = false
        isUpdating = false
        manager.stopUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if isRequested && !isUpdating {
                manager.startUpdatingLocation()
                isUpdating = true
            }
        case .denied, .restricted:
            isUpdating = false
            manager.stopUpdatingLocation()
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError, clError.code == .denied {
            isUpdating = false
        }
    }
}
