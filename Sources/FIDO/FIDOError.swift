import Foundation

public enum FIDOError: Error, LocalizedError, Equatable {
  case protocolViolation(String), bluetoothUnavailable, bluetoothDenied, timedOut, cancelled
  case unsupported(String), authenticator(UInt8), invalidResponse

  public var errorDescription: String? {
    switch self {
    case .protocolViolation: "The phone sent an invalid authentication message. Please try again."
    case .bluetoothUnavailable: "Bluetooth is unavailable on this Mac."
    case .bluetoothDenied: "Allow this app to use Bluetooth in System Settings → Privacy & Security → Bluetooth."
    case .timedOut: "Passkey authentication timed out. Try again and scan the new QR code."
    case .cancelled: "Passkey authentication was cancelled."
    case .unsupported(let reason): reason
    case .invalidResponse: "The phone’s passkey response did not match this website’s request."
    case .authenticator(let status):
      switch status {
      case 0x19: "This passkey is already registered."
      case 0x2e: "No matching passkey was found on your phone."
      case 0x27, 0x2d: "Authentication was cancelled on your phone."
      case 0x2f: "Authentication timed out on your phone."
      default: "Your phone could not complete passkey authentication (code \(status))."
      }
    }
  }
}
