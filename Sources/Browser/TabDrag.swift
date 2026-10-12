import Foundation

/// Positions are window-local, unshifted tab slots, never screen coordinates or
/// frames of the floating tab. This keeps the drag stable as slots are reordered.
public struct TabDrag {
  public let id: UUID
  public let initialCenter: CGFloat
  public var translation: CGFloat = 0
  public var center: CGFloat { initialCenter + translation }

  public init(id: UUID, initialCenter: CGFloat) {
    self.id = id
    self.initialCenter = initialCenter
  }

  public func reorderTarget(in ids: [UUID], frames: [UUID: CGRect]) -> UUID? {
    guard let index = ids.firstIndex(of: id), let frame = frames[id] else { return nil }
    if center > frame.midX {
      return ids.dropFirst(index + 1).last { frames[$0].map { center > $0.midX } ?? false }
    }
    return ids.prefix(index).first { frames[$0].map { center < $0.midX } ?? false }
  }
}
