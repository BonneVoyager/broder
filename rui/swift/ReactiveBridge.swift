import Foundation
import Observation

private let expectedProtocolVersion: UInt32 = 3

@_extern(c, "rui_protocol_version")
private func rui_protocol_version() -> UInt32

@_extern(c, "rui_root")
private func rui_root(_ rt: OpaquePointer) -> UInt64

@_extern(c, "rui_pending_updates_size")
private func rui_pending_updates_size(_ rt: OpaquePointer) -> Int

@_extern(c, "rui_read_updates")
private func rui_read_updates(_ rt: OpaquePointer, _ buffer: UnsafeMutablePointer<UInt8>?, _ capacity: Int) -> Int

@_extern(c, "rui_dispatch")
private func rui_dispatch(_ rt: OpaquePointer, _ action: UInt64, _ data: UnsafePointer<UInt8>?, _ len: Int)

@_extern(c, "rui_set_signal_bool")
private func rui_set_signal_bool(_ rt: OpaquePointer, _ signal: UInt64, _ value: Bool)

@_extern(c, "rui_set_signal_i64")
private func rui_set_signal_i64(_ rt: OpaquePointer, _ signal: UInt64, _ value: Int64)

@_extern(c, "rui_set_signal_f64")
private func rui_set_signal_f64(_ rt: OpaquePointer, _ signal: UInt64, _ value: Double)

@_extern(c, "rui_set_signal_string")
private func rui_set_signal_string(_ rt: OpaquePointer, _ signal: UInt64, _ data: UnsafePointer<UInt8>?, _ len: Int)

@_extern(c, "rui_set_signal_bytes")
private func rui_set_signal_bytes(_ rt: OpaquePointer, _ signal: UInt64, _ data: UnsafePointer<UInt8>?, _ len: Int)

@_extern(c, "rui_destroy")
private func rui_destroy(_ rt: OpaquePointer)

private enum ReactiveOp: UInt8 {
    case createSignal = 1
    case setSignal = 2
    case destroySignal = 3
    case createNode = 4
    case destroyNode = 5
    case setProp = 6
    case bindProp = 7
    case setAction = 8
    case insertChild = 9
    case removeChild = 10
    case setIfBranches = 11
    case setRoot = 12
}

private enum ReactiveValueType: UInt8 {
    case bool = 1
    case int64 = 2
    case double = 3
    case string = 4
    case bytes = 5
}

public enum ReactiveNodeKind: UInt8, Sendable {
    case column = 1
    case row = 2
    case stack = 3
    case text = 4
    case button = 5
    case textField = 6
    case toggle = 7
    case spacer = 8
    case ifNode = 9
    case forEach = 10
    case scroll = 11
    case lazyColumn = 12
    case lazyRow = 13
    case grid = 14
    case card = 15
    case section = 16
    case divider = 17
    case icon = 18
    case label = 19
    case badge = 20
    case progress = 21
    case link = 22
    case secureField = 23
    case textEditor = 24
    case slider = 25
    case stepper = 26
    case picker = 27
    case pickerOption = 28
    case image = 29
    case contextMenu = 30
    case menuItem = 31
}

public enum ReactiveProp: UInt8, Hashable, Sendable {
    case text = 1
    case placeholder = 2
    case enabled = 3
    case checked = 4
    case condition = 5
    case spacing = 6
    case padding = 7
    case fontSize = 8
    case alignment = 9
    case color = 10
    case fontWeight = 11
    case visible = 12
    case icon = 13
    case tooltip = 14
    case accessibilityLabel = 15
    case url = 16
    case monospaced = 17
    case selectable = 18
    case lineLimit = 19
    case indeterminate = 20
    case fraction = 21
    case valueF64 = 22
    case minF64 = 23
    case maxF64 = 24
    case stepF64 = 25
    case valueI64 = 26
    case minI64 = 27
    case maxI64 = 28
    case tag = 29
    case expanded = 30
    case axis = 31
    case columns = 32
    case controlStyle = 33
    case background = 34
    case cornerRadius = 35
    case borderOpacity = 36
    case opacity = 37
    case width = 38
    case height = 39
    case minWidth = 40
    case maxWidth = 41
    case minHeight = 42
    case maxHeight = 43
    case scrollTo = 44
    case anchorId = 45
    case showsIndicators = 46
    case hovered = 47
    case imageData = 48
    case clipCircle = 49
    case scale = 50
    case paddingH = 51
    case paddingV = 52
    case borderWidth = 53
    case borderColor = 54
    case underline = 55
    case animated = 56
    case contentShapeRect = 57
}

public enum ReactiveEvent: UInt8, Hashable, Sendable {
    case click = 1
    case submit = 2
    case hover = 3
}

public enum ReactiveAlignment: Int64, Sendable {
    case leading = 0
    case center = 1
    case trailing = 2
}

public enum ReactiveColor: Int64, Sendable {
    case primary = 0
    case secondary = 1
    case accent = 2
    case destructive = 3
    case success = 4
    case warning = 5
    case onAccent = 6
    case onContrast = 7
    case privateAccent = 8
}

public enum ReactiveFontWeight: Int64, Sendable {
    case regular = 0
    case medium = 1
    case semibold = 2
    case bold = 3
}

public enum ReactiveAxis: Int64, Sendable {
    case vertical = 0
    case horizontal = 1
    case both = 2
}

public enum ReactiveControlStyle: Int64, Sendable {
    case automatic = 0
    case bordered = 1
    case prominent = 2
    case plain = 3
    case segmented = 4
    case switchStyle = 5
    case checkbox = 6
    case circular = 7
    case ring = 8
}

public enum ReactiveSurface: Int64, Sendable {
    case none = 0
    case window = 1
    case card = 2
    case subtle = 3
    case accent = 4
    case destructive = 5
    case hover = 6
    case selection = 7
    case keycap = 8
    case glass = 9
    case soft = 10
    case contrast = 11
    case filled = 12
    case privateSelected = 13
    case privateInactive = 14
}

public enum ReactiveValue: Sendable, Equatable {
    case bool(Bool)
    case int64(Int64)
    case double(Double)
    case string(String)
    case bytes(Data)
}

@MainActor
@Observable
public final class ReactiveSignal<Value> {
    public var value: Value

    public init(_ value: Value) {
        self.value = value
    }
}

@MainActor
@Observable
public final class ReactiveNode: Identifiable {
    public let id: UInt64
    public let kind: ReactiveNodeKind
    public var children: [UInt64] = []
    public var staticProps: [ReactiveProp: ReactiveValue] = [:]
    public var boundProps: [ReactiveProp: UInt64] = [:]
    public var actions: [ReactiveEvent: UInt64] = [:]
    public var thenBranch: UInt64 = 0
    public var elseBranch: UInt64 = 0

    public init(id: UInt64, kind: ReactiveNodeKind) {
        self.id = id
        self.kind = kind
    }

    public func hasProp(_ prop: ReactiveProp) -> Bool {
        boundProps[prop] != nil || staticProps[prop] != nil
    }
}

@MainActor
@Observable
public final class ReactiveStore {
    public var rootId: UInt64 = 0

    @ObservationIgnored
    nonisolated(unsafe) private var runtime: OpaquePointer?
    @ObservationIgnored
    private let ownsRuntime: Bool
    @ObservationIgnored
    private var scratchBuffer: [UInt8] = []

    @ObservationIgnored
    private var boolSignals: [UInt64: ReactiveSignal<Bool>] = [:]
    @ObservationIgnored
    private var intSignals: [UInt64: ReactiveSignal<Int64>] = [:]
    @ObservationIgnored
    private var doubleSignals: [UInt64: ReactiveSignal<Double>] = [:]
    @ObservationIgnored
    private var stringSignals: [UInt64: ReactiveSignal<String>] = [:]
    @ObservationIgnored
    private var bytesSignals: [UInt64: ReactiveSignal<Data>] = [:]
    @ObservationIgnored
    private var nodes: [UInt64: ReactiveNode] = [:]

    public init(runtime: OpaquePointer, ownsRuntime: Bool = true) {
        precondition(rui_protocol_version() == expectedProtocolVersion, "rui protocol version mismatch")
        self.runtime = runtime
        self.ownsRuntime = ownsRuntime
        self.rootId = rui_root(runtime)
        drainUpdates()
    }

    deinit {
        if ownsRuntime, let runtime {
            rui_destroy(runtime)
        }
    }

    public func detach() {
        runtime = nil
    }

    public func node(for id: UInt64) -> ReactiveNode? {
        nodes[id]
    }

    public func allNodes() -> [ReactiveNode] {
        Array(nodes.values)
    }

    public func stringValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: String = "") -> String {
        if let sigId = node.boundProps[prop], let sig = stringSignals[sigId] {
            return sig.value
        }
        if case let .string(value) = node.staticProps[prop] {
            return value
        }
        return fallback
    }

    public func bytesValue(for node: ReactiveNode, prop: ReactiveProp) -> Data {
        if let sigId = node.boundProps[prop], let sig = bytesSignals[sigId] {
            return sig.value
        }
        if case let .bytes(value) = node.staticProps[prop] {
            return value
        }
        return Data()
    }

    public func boolValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: Bool = false) -> Bool {
        if let sigId = node.boundProps[prop], let sig = boolSignals[sigId] {
            return sig.value
        }
        if case let .bool(value) = node.staticProps[prop] {
            return value
        }
        return fallback
    }

    public func doubleValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: Double = 0) -> Double {
        if let sigId = node.boundProps[prop], let sig = doubleSignals[sigId] {
            return sig.value
        }
        if case let .double(value) = node.staticProps[prop] {
            return value
        }
        return fallback
    }

    public func optionalDouble(for node: ReactiveNode, prop: ReactiveProp) -> Double? {
        if let sigId = node.boundProps[prop], let sig = doubleSignals[sigId] {
            return sig.value
        }
        if case let .double(value) = node.staticProps[prop] {
            return value
        }
        return nil
    }

    public func intValue(for node: ReactiveNode, prop: ReactiveProp, default fallback: Int64 = 0) -> Int64 {
        if let sigId = node.boundProps[prop], let sig = intSignals[sigId] {
            return sig.value
        }
        if case let .int64(value) = node.staticProps[prop] {
            return value
        }
        return fallback
    }

    public func optionalInt(for node: ReactiveNode, prop: ReactiveProp) -> Int64? {
        if let sigId = node.boundProps[prop], let sig = intSignals[sigId] {
            return sig.value
        }
        if case let .int64(value) = node.staticProps[prop] {
            return value
        }
        return nil
    }

    public func dispatch(_ actionId: UInt64, payload: [UInt8] = []) {
        guard let runtime, actionId != 0 else { return }
        if payload.isEmpty {
            rui_dispatch(runtime, actionId, nil, 0)
        } else {
            payload.withUnsafeBufferPointer { ptr in
                rui_dispatch(runtime, actionId, ptr.baseAddress, ptr.count)
            }
        }
        drainUpdates()
    }

    public func setBool(signalId: UInt64, value: Bool) {
        guard let runtime, signalId != 0 else { return }
        rui_set_signal_bool(runtime, signalId, value)
        drainUpdates()
    }

    public func setInt(signalId: UInt64, value: Int64) {
        guard let runtime, signalId != 0 else { return }
        rui_set_signal_i64(runtime, signalId, value)
        drainUpdates()
    }

    public func setDouble(signalId: UInt64, value: Double) {
        guard let runtime, signalId != 0 else { return }
        rui_set_signal_f64(runtime, signalId, value)
        drainUpdates()
    }

    public func setString(signalId: UInt64, value: String) {
        guard let runtime, signalId != 0 else { return }
        let utf8 = Array(value.utf8)
        if utf8.isEmpty {
            rui_set_signal_string(runtime, signalId, nil, 0)
        } else {
            utf8.withUnsafeBufferPointer { ptr in
                rui_set_signal_string(runtime, signalId, ptr.baseAddress, ptr.count)
            }
        }
        drainUpdates()
    }

    public func setBytes(signalId: UInt64, value: Data) {
        guard let runtime, signalId != 0 else { return }
        if value.isEmpty {
            rui_set_signal_bytes(runtime, signalId, nil, 0)
        } else {
            value.withUnsafeBytes { raw in
                let ptr = raw.bindMemory(to: UInt8.self)
                rui_set_signal_bytes(runtime, signalId, ptr.baseAddress, ptr.count)
            }
        }
        drainUpdates()
    }

    public func drainUpdates() {
        guard let runtime else { return }
        let needed = rui_pending_updates_size(runtime)
        if needed == 0 { return }
        if scratchBuffer.count < needed {
            scratchBuffer = Array(repeating: 0, count: needed)
        }
        let written = scratchBuffer.withUnsafeMutableBufferPointer { ptr in
            rui_read_updates(runtime, ptr.baseAddress, needed)
        }
        guard written > 0 else { return }
        applyCommands(scratchBuffer[0..<written])
    }

    private func applyCommands(_ slice: ArraySlice<UInt8>) {
        var reader = CommandReader(bytes: slice)
        while !reader.isAtEnd {
            guard let rawOp = reader.readU8(), let op = ReactiveOp(rawValue: rawOp) else { return }
            switch op {
            case .createSignal:
                guard let id = reader.readU64(), let val = reader.readValue() else { return }
                createSignal(id: id, value: val)
            case .setSignal:
                guard let id = reader.readU64(), let val = reader.readValue() else { return }
                updateSignal(id: id, value: val)
            case .destroySignal:
                guard let id = reader.readU64() else { return }
                boolSignals.removeValue(forKey: id)
                intSignals.removeValue(forKey: id)
                doubleSignals.removeValue(forKey: id)
                stringSignals.removeValue(forKey: id)
                bytesSignals.removeValue(forKey: id)
            case .createNode:
                guard let id = reader.readU64(),
                      let rawKind = reader.readU8(),
                      let kind = ReactiveNodeKind(rawValue: rawKind) else { return }
                nodes[id] = ReactiveNode(id: id, kind: kind)
            case .destroyNode:
                guard let id = reader.readU64() else { return }
                nodes.removeValue(forKey: id)
                if rootId == id { rootId = 0 }
            case .setProp:
                guard let nodeId = reader.readU64(),
                      let rawProp = reader.readU8(),
                      let prop = ReactiveProp(rawValue: rawProp),
                      let val = reader.readValue() else { return }
                nodes[nodeId]?.staticProps[prop] = val
            case .bindProp:
                guard let nodeId = reader.readU64(),
                      let rawProp = reader.readU8(),
                      let prop = ReactiveProp(rawValue: rawProp),
                      let sigId = reader.readU64() else { return }
                nodes[nodeId]?.boundProps[prop] = sigId
            case .setAction:
                guard let nodeId = reader.readU64(),
                      let rawEvent = reader.readU8(),
                      let event = ReactiveEvent(rawValue: rawEvent),
                      let actionId = reader.readU64() else { return }
                nodes[nodeId]?.actions[event] = actionId
            case .insertChild:
                guard let parentId = reader.readU64(),
                      let childId = reader.readU64(),
                      let rawIndex = reader.readU32() else { return }
                if let parent = nodes[parentId] {
                    let index = min(Int(rawIndex), parent.children.count)
                    parent.children.insert(childId, at: index)
                }
            case .removeChild:
                guard let parentId = reader.readU64(),
                      let childId = reader.readU64() else { return }
                nodes[parentId]?.children.removeAll { $0 == childId }
            case .setIfBranches:
                guard let nodeId = reader.readU64(),
                      let thenId = reader.readU64(),
                      let elseId = reader.readU64() else { return }
                if let node = nodes[nodeId] {
                    node.thenBranch = thenId
                    node.elseBranch = elseId
                }
            case .setRoot:
                guard let id = reader.readU64() else { return }
                rootId = id
            }
        }
    }

    private func createSignal(id: UInt64, value: ReactiveValue) {
        switch value {
        case let .bool(v): boolSignals[id] = ReactiveSignal(v)
        case let .int64(v): intSignals[id] = ReactiveSignal(v)
        case let .double(v): doubleSignals[id] = ReactiveSignal(v)
        case let .string(v): stringSignals[id] = ReactiveSignal(v)
        case let .bytes(v): bytesSignals[id] = ReactiveSignal(v)
        }
    }

    private func updateSignal(id: UInt64, value: ReactiveValue) {
        switch value {
        case let .bool(v):
            if let sig = boolSignals[id] { sig.value = v } else { boolSignals[id] = ReactiveSignal(v) }
        case let .int64(v):
            if let sig = intSignals[id] { sig.value = v } else { intSignals[id] = ReactiveSignal(v) }
        case let .double(v):
            if let sig = doubleSignals[id] { sig.value = v } else { doubleSignals[id] = ReactiveSignal(v) }
        case let .string(v):
            if let sig = stringSignals[id] { sig.value = v } else { stringSignals[id] = ReactiveSignal(v) }
        case let .bytes(v):
            if let sig = bytesSignals[id] { sig.value = v } else { bytesSignals[id] = ReactiveSignal(v) }
        }
    }
}

private struct CommandReader {
    let bytes: ArraySlice<UInt8>
    var index: Int

    init(bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        self.index = bytes.startIndex
    }

    var isAtEnd: Bool { index >= bytes.endIndex }

    mutating func readU8() -> UInt8? {
        guard index < bytes.endIndex else { return nil }
        let value = bytes[index]
        index += 1
        return value
    }

    mutating func readU32() -> UInt32? {
        guard index + 4 <= bytes.endIndex else { return nil }
        var value: UInt32 = 0
        for shift in 0..<4 {
            value |= UInt32(bytes[index + shift]) << (shift * 8)
        }
        index += 4
        return value
    }

    mutating func readU64() -> UInt64? {
        guard index + 8 <= bytes.endIndex else { return nil }
        var value: UInt64 = 0
        for shift in 0..<8 {
            value |= UInt64(bytes[index + shift]) << (shift * 8)
        }
        index += 8
        return value
    }

    mutating func readValue() -> ReactiveValue? {
        guard let rawTag = readU8(), let tag = ReactiveValueType(rawValue: rawTag) else { return nil }
        switch tag {
        case .bool:
            guard let b = readU8() else { return nil }
            return .bool(b != 0)
        case .int64:
            guard let raw = readU64() else { return nil }
            return .int64(Int64(bitPattern: raw))
        case .double:
            guard let raw = readU64() else { return nil }
            return .double(Double(bitPattern: raw))
        case .string:
            guard let len = readU32() else { return nil }
            let count = Int(len)
            guard index + count <= bytes.endIndex else { return nil }
            let slice = bytes[index..<(index + count)]
            index += count
            return .string(String(decoding: slice, as: UTF8.self))
        case .bytes:
            guard let len = readU32() else { return nil }
            let count = Int(len)
            guard index + count <= bytes.endIndex else { return nil }
            let slice = bytes[index..<(index + count)]
            index += count
            return .bytes(Data(slice))
        }
    }
}
