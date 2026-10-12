import CoreBluetooth
import Foundation

@MainActor
final class HybridBluetoothDiscovery: NSObject, @preconcurrency CBCentralManagerDelegate {
  private var manager: CBCentralManager?
  private var continuation: CheckedContinuation<HybridAdvertisement, Error>?
  private var key = Data()
  private var status: ((Bool) -> Void)?

  func discover(key: Data, status: @escaping (Bool) -> Void) async throws -> HybridAdvertisement {
    guard continuation == nil else { throw FIDOError.protocolViolation("Discovery already active") }
    self.key = key; self.status = status
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        guard !Task.isCancelled else { continuation.resume(throwing: FIDOError.cancelled); return }
        self.continuation = continuation
        manager = CBCentralManager(delegate: self, queue: .main,
          options: [CBCentralManagerOptionShowPowerAlertKey: false])
      }
    } onCancel: {
      Task { @MainActor in self.cancel() }
    }
  }

  func cancel() { finish(.failure(FIDOError.cancelled)) }

  private func finish(_ result: Result<HybridAdvertisement, Error>) {
    let pending = continuation; continuation = nil
    manager?.stopScan(); manager?.delegate = nil; manager = nil
    key = Data(); status = nil
    pending?.resume(with: result)
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard continuation != nil else { return }
    switch central.state {
    case .poweredOn:
      status?(true)
      // A service filter can miss service-data-only advertisements on macOS.
      // Scan while this request is visible, then inspect only FIDO service data.
      central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    case .poweredOff:
      status?(false)
    case .unauthorized: finish(.failure(FIDOError.bluetoothDenied))
    case .unsupported: finish(.failure(FIDOError.bluetoothUnavailable))
    case .resetting, .unknown: break
    @unknown default: finish(.failure(FIDOError.bluetoothUnavailable))
    }
  }

  func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber) {
    guard continuation != nil,
      let services = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] else { return }
    for (uuid, data) in services where uuid == CBUUID(string: "FFF9") || uuid == CBUUID(string: "FDE2") {
      guard let plaintext = CableCryptography.decryptAdvert(data, key: key),
        let advert = try? HybridAdvertisement(plaintext: plaintext) else { continue }
      finish(.success(advert)); return
    }
  }
}
