import AppKit
import Observation
import os
import SwiftUI

@_extern(c, "rui_test_fixture_create")
private func rui_test_fixture_create() -> OpaquePointer

@_extern(c, "rui_test_spacer_row_create")
private func rui_test_spacer_row_create() -> OpaquePointer

@_extern(c, "rui_test_schema")
private func rui_test_schema(_ len: UnsafeMutablePointer<Int>) -> UnsafePointer<UInt8>

private final class Flag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)
    func set() { state.withLock { $0 = true } }
    var value: Bool { state.withLock { $0 } }
}

private func check(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if !condition {
        fputs("FAIL (\(file):\(line)): \(message)\n", stderr)
        exit(1)
    }
}

/// One line per enum in the format of the Zig fixture's `schema`.
private func schema<E: CaseIterable & RawRepresentable>(_ type: E.Type) -> String where E.RawValue: BinaryInteger {
    let cases = type.allCases.map { value in
        let name = String(describing: value).reduce(into: "") { $0 += $1.isUppercase ? "_\($1.lowercased())" : String($1) }
        return " \(name)=\(value.rawValue)"
    }
    return String(describing: type).replacingOccurrences(of: "Reactive", with: "") + ":" + cases.joined() + "\n"
}

private func checkProtocolEnums() {
    var count = 0
    let bytes = rui_test_schema(&count)
    let zig = String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
    let swift = schema(ReactiveOp.self) + schema(ReactiveValueType.self) + schema(ReactiveNodeKind.self) + schema(ReactiveProp.self)
        + schema(ReactiveEvent.self) + schema(ReactiveAlignment.self) + schema(ReactiveFontWeight.self)
        + schema(ReactiveAxis.self) + schema(ReactiveControlStyle.self) + schema(ReactiveSystemColor.self)
    for (expected, actual) in zip(zig.split(separator: "\n"), swift.split(separator: "\n")) {
        check(expected == actual, "ReactiveBridge.swift differs from protocol.zig\n  zig:   \(expected)\n  swift: \(actual)")
    }
    check(zig == swift, "ReactiveBridge.swift and protocol.zig declare different enums")
}

@MainActor
private func findButton(_ store: ReactiveStore, titled title: String) -> ReactiveNode? {
    store.allNodes().first { node in
        node.kind == .button && store.stringValue(for: node, prop: .text) == title
    }
}

@MainActor
private func findTextField(_ store: ReactiveStore, placeholder: String) -> ReactiveNode? {
    store.allNodes().first { node in
        node.kind == .textField && store.stringValue(for: node, prop: .placeholder) == placeholder
    }
}

@MainActor
private func findNode(_ store: ReactiveStore, kind: ReactiveNodeKind) -> ReactiveNode? {
    store.allNodes().first { $0.kind == kind }
}

@MainActor
private func findText(_ store: ReactiveStore, kind: ReactiveNodeKind, _ text: String) -> ReactiveNode {
    store.allNodes().first { $0.kind == kind && store.stringValue(for: $0, prop: .text) == text }!
}

@MainActor
private func runAllTests() {
    checkProtocolEnums()

    let store = ReactiveStore(runtime: rui_test_fixture_create())

    check(store.rootId != 0, "root node ID must be non-zero")
    check(store.node(for: store.rootId)?.kind == .scroll, "root node must be scroll container")

    let ifNode = findNode(store, kind: .ifNode)!
    check(ifNode.thenBranch != 0 && ifNode.elseBranch != 0, "If node must have both branches")
    check(!store.boolValue(for: ifNode, prop: .condition), "initial active condition must be false")

    let forEachNode = findNode(store, kind: .forEach)!
    check(forEachNode.children.count == 3, "expected 3 initial items")

    let greetingNode = findText(store, kind: .text, "Idle: Guest")
    let countNode = findText(store, kind: .text, "0")
    let parityNode = findText(store, kind: .badge, "even")
    let summaryNode = findText(store, kind: .text, "1/3")

    for expectedKind in ReactiveNodeKind.allCases {
        check(findNode(store, kind: expectedKind) != nil, "expected node kind \(expectedKind)")
    }

    let imageNode = findNode(store, kind: .image)!
    check(store.bytesValue(for: imageNode, prop: .bytes).isEmpty, "initial favicon bytes should be empty")
    let rawBytes = Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0x00, 0xFE])
    store.set(imageNode, .bytes, .bytes(rawBytes))
    check(store.bytesValue(for: imageNode, prop: .bytes) == rawBytes, "binary image bytes must round-trip without UTF-8 corruption")

    let ctxMenuNode = findNode(store, kind: .contextMenu)!
    check(ctxMenuNode.thenBranch != 0 && ctxMenuNode.children.count == 1, "contextMenu must wrap content and menu items")
    let hoveredBtn = store.node(for: ctxMenuNode.thenBranch)!
    let glass = store.colorValue(for: hoveredBtn, prop: .background)!
    check(glass.light.base.system == .window && glass.light.toward.system == .primary, "a blended colour must keep both of its colours")
    check(glass.light.mix == 0.18 && glass.dark.mix == 0.22, "a colour must keep its tone for each appearance")
    let outline = store.colorValue(for: hoveredBtn, prop: .borderColor)!
    check(outline.light.base == ReactiveColor.Base(system: .custom, red: 0x1F, green: 0x66, blue: 0xDB) && outline.dark.alpha == 0.5, "a hex colour must keep its channels and opacity")
    check(store.colorValue(for: findText(store, kind: .text, "Controls"), prop: .color) == .system(.secondary), "a system colour must arrive as itself")
    store.set(hoveredBtn, .hovered, .bool(true))
    check(store.boolValue(for: hoveredBtn, prop: .hovered), "hovered binding must update")

    let scrollNode = store.node(for: store.rootId)!
    let summaryColumn = store.allNodes().first { $0.kind == .column && $0.children.contains(summaryNode.id) }!
    check(scrollNode.revealCount == 0, "nothing is revealed before it is asked for")
    check(store.click("Reveal Summary"), "Reveal Summary must be clickable")
    check(scrollNode.revealTarget == summaryColumn.id && scrollNode.revealCount == 1, "reveal must reach the enclosing scroll node")
    check(store.click("Reveal Summary"), "Reveal Summary must stay clickable")
    check(scrollNode.revealCount == 2, "revealing the same node again must be a new request")

    let sliderNode = findNode(store, kind: .slider)!
    let scaleNode = findText(store, kind: .text, "100%")
    store.set(sliderNode, .value, .double(1.5))
    check(store.stringValue(for: scaleNode, prop: .text) == "150%", "scale label must react to Slider update")

    let stepperNode = findNode(store, kind: .stepper)!
    store.set(stepperNode, .value, .double(4))
    check(store.doubleValue(for: stepperNode, prop: .value) == 4, "Stepper value must update")

    let pickerNode = findNode(store, kind: .picker)!
    let modeBadge = findText(store, kind: .badge, "Alpha")
    store.set(pickerNode, .selection, .int64(1))
    check(store.stringValue(for: modeBadge, prop: .text) == "Beta", "mode badge must react to Picker update")

    let minusButton = findButton(store, titled: "-")!
    check(!store.boolValue(for: minusButton, prop: .enabled, default: true), "- button should start disabled")
    check(!store.click("-"), "a disabled button must not be clickable")

    let countNotified = Flag()
    let greetingNotified = Flag()
    withObservationTracking {
        _ = store.stringValue(for: countNode, prop: .text)
    } onChange: {
        countNotified.set()
    }
    withObservationTracking {
        _ = store.stringValue(for: greetingNode, prop: .text)
    } onChange: {
        greetingNotified.set()
    }

    check(store.click("+"), "+ button must be clickable")
    check(countNotified.value, "incrementing counter must notify count observer")
    check(!greetingNotified.value, "incrementing counter must NOT notify unrelated greeting observer")
    check(store.stringValue(for: countNode, prop: .text) == "1", "count should be 1")
    check(store.stringValue(for: parityNode, prop: .text) == "odd", "parity should be odd")
    check(store.boolValue(for: minusButton, prop: .enabled, default: false), "- button should become enabled")

    let nameField = findTextField(store, placeholder: "Name")!
    store.set(nameField, .text, .string("Ada"))
    check(store.stringValue(for: greetingNode, prop: .text) == "Idle: Ada", "greeting must react to name edit")

    let ifConditionNotified = Flag()
    withObservationTracking {
        _ = store.boolValue(for: ifNode, prop: .condition)
    } onChange: {
        ifConditionNotified.set()
    }
    check(!store.click("Deactivate"), "a button in the branch that is not shown must not be clickable")
    check(store.click("Activate"), "Activate must be clickable")
    check(ifConditionNotified.value, "Activate must notify If condition observer")
    check(store.boolValue(for: ifNode, prop: .condition), "active should now be true")
    check(store.stringValue(for: greetingNode, prop: .text) == "Active: Ada", "greeting must update on activate")

    let progressNode = store.allNodes().first { $0.kind == .progress && $0.hasProp(.fraction) }!
    let initialChildIds = forEachNode.children
    let draftField = findTextField(store, placeholder: "New item")!
    let addButton = findButton(store, titled: "Add")!
    check(!store.boolValue(for: addButton, prop: .enabled, default: true), "Add button should be disabled when draft is empty")

    store.set(draftField, .text, .string("fourth"))
    check(store.boolValue(for: addButton, prop: .enabled, default: false), "Add button should enable when draft is non-empty")
    check(store.click("Add"), "Add must be clickable")

    check(forEachNode.children.count == 4, "expected 4 items after append")
    check(Array(forEachNode.children.prefix(3)) == initialChildIds, "existing item NodeIds must remain identical on append")
    check(store.stringValue(for: draftField, prop: .text).isEmpty, "draft field should clear after adding item")
    check(store.stringValue(for: summaryNode, prop: .text) == "1/4", "summary must update after append")
    check(abs(store.doubleValue(for: progressNode, prop: .fraction) - 0.25) < 0.001, "progress fraction must be 0.25")

    let addedRow = store.node(for: forEachNode.children[3])!
    let addedToggle = addedRow.children.compactMap { store.node(for: $0) }.first { $0.kind == .toggle }!
    check(store.stringValue(for: addedToggle, prop: .text) == "fourth", "the new row must show the draft's text")
    store.set(addedToggle, .checked, .bool(true))
    check(store.stringValue(for: summaryNode, prop: .text) == "2/4", "summary must react to item-local toggle")
    check(abs(store.doubleValue(for: progressNode, prop: .fraction) - 0.5) < 0.001, "progress fraction must update to 0.5")

    let removedRowId = initialChildIds[0]
    check(store.click("Remove"), "Remove must be clickable")

    check(forEachNode.children.count == 3, "expected 3 items after removal")
    check(!forEachNode.children.contains(removedRowId), "removed row ID must be gone from ForEach")
    check(store.node(for: removedRowId) == nil, "removed row must be destroyed from store")
    check(forEachNode.children[0] == initialChildIds[1], "second item must keep its exact NodeId")
    check(forEachNode.children[1] == initialChildIds[2], "third item must keep its exact NodeId")
    check(store.stringValue(for: summaryNode, prop: .text) == "1/3", "summary must reflect removed item")

    _ = NSApplication.shared
    let hosting = NSHostingView(rootView: ReactiveRootView(store: store))
    hosting.frame = NSRect(x: 0, y: 0, width: 560, height: 640)
    hosting.layoutSubtreeIfNeeded()
    check(hosting.fittingSize.width > 0 && hosting.fittingSize.height > 0, "SwiftUI hosting view must produce non-zero layout size")

    check(store.click("+"), "+ must stay clickable")
    check(store.click("Deactivate"), "Deactivate must be clickable once shown")
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    hosting.layoutSubtreeIfNeeded()
    check(!store.boolValue(for: ifNode, prop: .condition), "active should be false after Deactivate")

    // A spacer takes only the width its neighbours leave. Given an equal share
    // instead, the labels would wrap at a width that holds them on one line.
    let rowStore = ReactiveStore(runtime: rui_test_spacer_row_create())
    let oneLine = NSHostingController(rootView: ReactiveRootView(store: rowStore).fixedSize()).sizeThatFits(in: CGSize(width: CGFloat.infinity, height: .infinity))
    let snug = NSHostingController(rootView: ReactiveRootView(store: rowStore)).sizeThatFits(in: CGSize(width: oneLine.width + 4, height: .infinity))
    check(snug.height == oneLine.height, "a spacer must leave its neighbours the width they need (one line is \(oneLine.height) tall, got \(snug.height))")

    print("PASS swiftui_backend: protocol enums, every view primitive, @Observable isolation, If, ForEach, click driver, and SwiftUI layout")
}

@main
enum TestsEntrypoint {
    @MainActor
    static func main() {
        runAllTests()
    }
}
