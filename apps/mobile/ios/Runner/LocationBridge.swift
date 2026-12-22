import CoreLocation
import Flutter
import UIKit

/// Location for What's below on iOS.
///
/// Reads location only from the location services the user already turned on.
/// It never changes system settings. Permission is requested only when the
/// Flutter side asks for it after the user taps a location action.
final class LocationBridge: NSObject, CLLocationManagerDelegate, FlutterStreamHandler {
  static let shared = LocationBridge()

  private let manager = CLLocationManager()
  private var events: FlutterEventSink?
  private var pendingPermission: FlutterResult?
  private var listening = false

  static func register(messenger: FlutterBinaryMessenger) {
    let bridge = LocationBridge.shared
    bridge.manager.delegate = bridge
    bridge.manager.desiredAccuracy = kCLLocationAccuracyBest
    bridge.manager.distanceFilter = kCLDistanceFilterNone

    FlutterMethodChannel(name: "in.aeroverse.aeroverse/location", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "hasPermission":
          result(bridge.hasPermission())
        case "requestPermission":
          bridge.requestPermission(result)
        case "readLastFix":
          result(bridge.lastFix())
        default:
          result(FlutterMethodNotImplemented)
        }
      }

    FlutterEventChannel(name: "in.aeroverse.aeroverse/location_updates", binaryMessenger: messenger)
      .setStreamHandler(bridge)
  }

  private func hasPermission() -> Bool {
    switch manager.authorizationStatus {
    case .authorizedAlways, .authorizedWhenInUse:
      return true
    default:
      return false
    }
  }

  private func requestPermission(_ result: @escaping FlutterResult) {
    if hasPermission() {
      result(true)
      return
    }
    if manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted {
      result(false)
      return
    }
    if pendingPermission != nil {
      result(FlutterError(code: "busy", message: "A location permission request is already open.", details: nil))
      return
    }
    pendingPermission = result
    manager.requestWhenInUseAuthorization()
  }

  private func locationMap(_ location: CLLocation) -> [String: Any]? {
    guard location.horizontalAccuracy >= 0 else { return nil }
    var map: [String: Any] = [
      "event": "fix",
      "latitude": location.coordinate.latitude,
      "longitude": location.coordinate.longitude,
      "accuracy": location.horizontalAccuracy,
      "time": Int(location.timestamp.timeIntervalSince1970 * 1000),
      "provider": "gps",
    ]
    if location.verticalAccuracy >= 0 {
      map["altitude"] = location.altitude
    }
    if location.speed >= 0 {
      map["speed"] = location.speed
    }
    if location.course >= 0 {
      map["bearing"] = location.course
    }
    return map
  }

  private func lastFix() -> [String: Any]? {
    guard hasPermission(), let location = manager.location else { return nil }
    return locationMap(location)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.events = events
    guard hasPermission() else {
      events(FlutterError(code: "denied", message: "Location permission is not granted.", details: nil))
      return nil
    }
    guard CLLocationManager.locationServicesEnabled() else {
      events(FlutterError(code: "no_provider", message: "Location is turned off. AeroVerse does not turn it on.", details: nil))
      return nil
    }
    listening = true
    manager.startUpdatingLocation()
    if let location = manager.location, let map = locationMap(location) {
      events(map)
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    listening = false
    manager.stopUpdatingLocation()
    events = nil
    return nil
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard listening, let events = events else { return }
    for location in locations {
      if let map = locationMap(location) {
        events(map)
      }
    }
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    guard listening, let events = events else { return }
    if let clError = error as? CLError, clError.code == .denied {
      events(FlutterError(code: "denied", message: "Location permission is not granted.", details: nil))
    }
    // A temporary failure to get a fix keeps the updates running.
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    let status = manager.authorizationStatus
    if let pending = pendingPermission, status != .notDetermined {
      pendingPermission = nil
      pending(hasPermission())
    }
    if listening, status == .denied || status == .restricted {
      events?(FlutterError(code: "denied", message: "Location permission is not granted.", details: nil))
    }
  }
}
