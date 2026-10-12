import CoreLocation
import WebKit

// WKUIDelegate has no geolocation permission callback in the macOS 15 SDK.
// A public WKUserScript + Core Location bridge lets Settings control location
// for the actual requesting frame's security origin, without WebKit SPI.
@MainActor
final class GeolocationBridge: NSObject, WKScriptMessageHandlerWithReply {
  private let permissions: PermissionStore
  private let dialogs: BrowserDialogStore
  private let location = LocationProvider()

  init(permissions: PermissionStore, dialogs: BrowserDialogStore) { self.permissions = permissions; self.dialogs = dialogs }

  func install(in controller: WKUserContentController) {
    controller.removeScriptMessageHandler(forName: "broderLocation")
    controller.addScriptMessageHandler(self, contentWorld: .page, name: "broderLocation")
    // Popup configurations share scripts with the opener. Install only once.
    if !controller.userScripts.contains(where: { $0.source == Self.script }) {
      controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }
  }

  func userContentController(_ controller: WKUserContentController,
    didReceive message: WKScriptMessage, replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
  ) {
    let origin = SiteOrigin(message.frameInfo.securityOrigin)
    Task { @MainActor in
      guard await permissions.request([.location], origin: origin, dialogs: dialogs) else {
        replyHandler(["error": ["code": 1, "message": "Location permission denied."]], nil)
        return
      }
      location.fetch { [weak self] result in
        guard let self, self.permissions.decision(for: .location, origin: origin.key) != .block else {
          replyHandler(["error": ["code": 1, "message": "Location permission denied."]], nil)
          return
        }
        replyHandler(result, nil)
      }
    }
  }

  static let script = #"""
    (() => {
      const bridge = window.webkit.messageHandlers.broderLocation;
      const watches = new Map();
      let nextId = 1;
      const error = (code, message) => ({ code, message, PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
      function get(success, failure, options = {}) {
        if (typeof success !== 'function') throw new TypeError('A success callback is required');
        const policy = document.permissionsPolicy || document.featurePolicy;
        if (!window.isSecureContext || (policy && !policy.allowsFeature('geolocation'))) {
          queueMicrotask(() => failure?.(error(1, 'Location permission denied.')));
          return;
        }
        let settled = false;
        const timeout = options.timeout === undefined ? Infinity : Math.max(0, Number(options.timeout));
        const timer = Number.isFinite(timeout) ? setTimeout(() => {
          settled = true; failure?.(error(3, 'Location request timed out.'));
        }, timeout) : null;
        bridge.postMessage({}).then(result => {
          if (settled) return;
          settled = true; clearTimeout(timer);
          if (result.error) failure?.(error(result.error.code, result.error.message));
          else success(result);
        }, () => {
          if (settled) return;
          settled = true; clearTimeout(timer);
          failure?.(error(2, 'Location is unavailable.'));
        });
      }
      Object.defineProperty(navigator, 'geolocation', { configurable: false, value: Object.freeze({
        getCurrentPosition: get,
        watchPosition(success, failure, options) {
          if (typeof success !== 'function') throw new TypeError('A success callback is required');
          const id = nextId++;
          const update = () => get(position => {
            if (watches.has(id)) success(position);
          }, err => {
            if (!watches.has(id)) return;
            failure?.(err);
            if (err.code === 1) { clearInterval(watches.get(id)); watches.delete(id); }
          }, options);
          watches.set(id, setInterval(update, 10000));
          update(); return id;
        },
        clearWatch(id) { clearInterval(watches.get(id)); watches.delete(id); }
      }) });
      window.addEventListener('pagehide', () => { for (const timer of watches.values()) clearInterval(timer); watches.clear(); });
    })();
    """#
}

@MainActor
private final class LocationProvider: NSObject, @preconcurrency CLLocationManagerDelegate {
  private let manager = CLLocationManager()
  private var callbacks: [([String: Any]) -> Void] = []
  private var timeout: Task<Void, Never>?

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
  }

  func fetch(_ callback: @escaping ([String: Any]) -> Void) {
    callbacks.append(callback)
    guard callbacks.count == 1 else { return }
    timeout = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(30)) } catch { return }
      self?.finish(["error": ["code": 3, "message": "Location request timed out."]])
    }
    switch manager.authorizationStatus {
    case .notDetermined: manager.requestWhenInUseAuthorization()
    case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
    default: finish(["error": ["code": 1, "message": "Location access is blocked in macOS Privacy & Security."]])
    }
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    guard !callbacks.isEmpty else { return }
    switch manager.authorizationStatus {
    case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
    case .denied, .restricted: finish(["error": ["code": 1, "message": "Location permission denied."]])
    default: break
    }
  }

  func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
    finish([
      "coords": [
        "latitude": location.coordinate.latitude, "longitude": location.coordinate.longitude,
        "accuracy": location.horizontalAccuracy, "altitude": location.altitude,
        "altitudeAccuracy": location.verticalAccuracy >= 0 ? location.verticalAccuracy as Any : NSNull(),
        "heading": location.course >= 0 ? location.course as Any : NSNull(),
        "speed": location.speed >= 0 ? location.speed as Any : NSNull(),
      ],
      "timestamp": location.timestamp.timeIntervalSince1970 * 1000,
    ])
  }

  func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    finish(["error": ["code": 2, "message": error.localizedDescription]])
  }

  private func finish(_ result: [String: Any]) {
    timeout?.cancel()
    timeout = nil
    manager.stopUpdatingLocation()
    let pending = callbacks
    callbacks.removeAll()
    for callback in pending { callback(result) }
  }
}
