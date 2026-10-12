import Foundation

@MainActor
protocol PhoneTunnelConnecting: AnyObject {
  func connect(qr: HybridQRCode, status: @escaping (HybridAuthenticationStatus) -> Void) async throws -> HybridTunnelConnection
  func cancel()
}

@MainActor
final class PhoneTunnelConnector: PhoneTunnelConnecting {
  private let bluetooth = HybridBluetoothDiscovery()
  private var socket: TunnelWebSocket?

  func connect(qr: HybridQRCode, status: @escaping (HybridAuthenticationStatus) -> Void) async throws -> HybridTunnelConnection {
    let advert = try await bluetooth.discover(key: qr.advertKey) { status($0 ? .waitingForPhone : .bluetoothPoweredOff) }
    try Task.checkCancellation()
    status(.connecting)
    let socket = TunnelWebSocket(url: advert.url(tunnelID: qr.tunnelID))
    self.socket = socket
    try await socket.connect()
    return try await HybridTunnelConnection.connect(socket: socket, qr: qr, advert: advert)
  }

  func cancel() { bluetooth.cancel(); socket?.close(); socket = nil }
}
