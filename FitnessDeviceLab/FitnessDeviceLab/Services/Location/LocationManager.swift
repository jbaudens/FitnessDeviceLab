import Foundation
import CoreLocation

public class LocationManager: NSObject, LocationProvider, CLLocationManagerDelegate {
    
    private let manager = CLLocationManager()
    
    public var currentAltitude: Double? // In meters
    
    public override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }
    
    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            // CoreLocation indicates invalid altitude via negative verticalAccuracy (sea level 0.0m is valid when verticalAccuracy >= 0).
            if location.verticalAccuracy >= 0 {
                currentAltitude = location.altitude
            } else {
                currentAltitude = nil
            }
        }
    }
    
    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        #if os(macOS)
        if manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
        #else
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
        #endif
    }
    
    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("Location Manager Error: \(error.localizedDescription)")
        currentAltitude = nil
    }
}
