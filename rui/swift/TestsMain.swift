import AppKit
import Observation
import os
import SwiftUI

@_extern(c, "rui_test_fixture_create")
private func rui_test_fixture_create() -> OpaquePointer?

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
private func runAllTests() {
    guard let runtime = rui_test_fixture_create() else {
        check(false, "rui_test_fixture_create returned nil")
        return
    }
    let store = ReactiveStore(runtime: runtime)

    check(store.rootId != 0, "root node ID must be non-zero")
    check(store.node(for: store.rootId)?.kind == .scroll, "root node must be scroll container")

    let ifNode = findNode(store, kind: .ifNode)!
    check(ifNode.thenBranch != 0 && ifNode.elseBranch != 0, "If node must have both branches")
    check(!store.boolValue(for: ifNode, prop: .condition), "initial active condition must be false")

    let forEachNode = findNode(store, kind: .forEach)!
    check(forEachNode.children.count == 3, "expected 3 initial items")

    let greetingNode = store.allNodes().first {
        $0.kind == .text && store.stringValue(for: $0, prop: .text) == "Idle: Guest"
    }!
    let countNode = store.allNodes().first {
        $0.kind == .text && store.stringValue(for: $0, prop: .text) == "0"
    }!
    let parityNode = store.allNodes().first {
        $0.kind == .badge && store.stringValue(for: $0, prop: .text) == "even"
    }!
    let summaryNode = store.allNodes().first {
        $0.kind == .text && store.stringValue(for: $0, prop: .text) == "1/3"
    }!

    for expectedKind in [ReactiveNodeKind.card, .section, .grid, .divider, .icon, .image, .contextMenu, .menuItem, .label, .badge, .progress, .slider, .stepper, .picker, .pickerOption, .secureField, .textEditor, .link] {
        check(findNode(store, kind: expectedKind) != nil, "expected node kind \(expectedKind)")
    }

    let imageNode = findNode(store, kind: .image)!
    check(store.bytesValue(for: imageNode, prop: .imageData).isEmpty, "initial favicon bytes should be empty")
    let rawBytes = Data([0x89, 0x50, 0x4E, 0x47, 0xFF, 0x00, 0xFE])
    store.setBytes(signalId: imageNode.boundProps[.imageData]!, value: rawBytes)
    check(store.bytesValue(for: imageNode, prop: .imageData) == rawBytes, "binary image bytes must round-trip without UTF-8 corruption")

    let ctxMenuNode = findNode(store, kind: .contextMenu)!
    check(ctxMenuNode.thenBranch != 0 && ctxMenuNode.children.count == 1, "contextMenu must wrap content and menu items")
    let hoveredBtn = store.node(for: ctxMenuNode.thenBranch)!
    store.setBool(signalId: hoveredBtn.boundProps[.hovered]!, value: true)
    check(store.boolValue(for: hoveredBtn, prop: .hovered), "hovered binding must update")

    let scrollNode = store.node(for: store.rootId)!
    store.setInt(signalId: scrollNode.boundProps[.scrollTo]!, value: 2)
    check(store.intValue(for: scrollNode, prop: .scrollTo) == 2, "scroll_to signal must update")

    let sliderNode = findNode(store, kind: .slider)!
    let scaleNode = store.allNodes().first {
        $0.kind == .text && store.stringValue(for: $0, prop: .text) == "100%"
    }!
    store.setDouble(signalId: sliderNode.boundProps[.valueF64]!, value: 1.5)
    check(store.stringValue(for: scaleNode, prop: .text) == "150%", "scale label must react to Slider update")

    let pickerNode = findNode(store, kind: .picker)!
    let modeBadge = store.allNodes().first {
        $0.kind == .badge && store.stringValue(for: $0, prop: .text) == "Alpha"
    }!
    store.setInt(signalId: pickerNode.boundProps[.valueI64]!, value: 1)
    check(store.stringValue(for: modeBadge, prop: .text) == "Beta", "mode badge must react to Picker update")

    let plusButton = findButton(store, titled: "+")!
    let minusButton = findButton(store, titled: "-")!
    check(!store.boolValue(for: minusButton, prop: .enabled, default: true), "- button should start disabled")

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

    store.dispatch(plusButton.actions[.click]!)
    check(countNotified.value, "incrementing counter must notify count observer")
    check(!greetingNotified.value, "incrementing counter must NOT notify unrelated greeting observer")
    check(store.stringValue(for: countNode, prop: .text) == "1", "count should be 1")
    check(store.stringValue(for: parityNode, prop: .text) == "odd", "parity should be odd")
    check(store.boolValue(for: minusButton, prop: .enabled, default: false), "- button should become enabled")

    let nameField = findTextField(store, placeholder: "Name")!
    store.setString(signalId: nameField.boundProps[.text]!, value: "Ada")
    check(store.stringValue(for: greetingNode, prop: .text) == "Idle: Ada", "greeting must react to name edit")

    let activateButton = findButton(store, titled: "Activate")!
    let ifConditionNotified = Flag()
    withObservationTracking {
        _ = store.boolValue(for: ifNode, prop: .condition)
    } onChange: {
        ifConditionNotified.set()
    }
    store.dispatch(activateButton.actions[.click]!)
    check(ifConditionNotified.value, "Activate must notify If condition observer")
    check(store.boolValue(for: ifNode, prop: .condition), "active should now be true")
    check(store.stringValue(for: greetingNode, prop: .text) == "Active: Ada", "greeting must update on activate")

    let progressNode = store.allNodes().first { $0.kind == .progress && $0.hasProp(.fraction) }!
    let initialChildIds = forEachNode.children
    let draftField = findTextField(store, placeholder: "New item")!
    let addButton = findButton(store, titled: "Add")!
    check(!store.boolValue(for: addButton, prop: .enabled, default: true), "Add button should be disabled when draft is empty")

    store.setString(signalId: draftField.boundProps[.text]!, value: "fourth")
    check(store.boolValue(for: addButton, prop: .enabled, default: false), "Add button should enable when draft is non-empty")
    store.dispatch(addButton.actions[.click]!)

    check(forEachNode.children.count == 4, "expected 4 items after append")
    check(Array(forEachNode.children.prefix(3)) == initialChildIds, "existing item NodeIds must remain identical on append")
    check(store.stringValue(for: draftField, prop: .text).isEmpty, "draft field should clear after adding item")
    check(store.stringValue(for: summaryNode, prop: .text) == "1/4", "summary must update after append")
    check(abs(store.doubleValue(for: progressNode, prop: .fraction) - 0.25) < 0.001, "progress fraction must be 0.25")

    let addedRow = store.node(for: forEachNode.children[3])!
    let addedToggle = addedRow.children.compactMap { store.node(for: $0) }.first { $0.kind == .toggle }!
    store.setBool(signalId: addedToggle.boundProps[.checked]!, value: true)
    check(store.stringValue(for: summaryNode, prop: .text) == "2/4", "summary must react to item-local toggle")
    check(abs(store.doubleValue(for: progressNode, prop: .fraction) - 0.5) < 0.001, "progress fraction must update to 0.5")

    let removedRowId = initialChildIds[0]
    let firstRow = store.node(for: removedRowId)!
    let removeBtn = firstRow.children.compactMap { store.node(for: $0) }.first { $0.kind == .button }!
    store.dispatch(removeBtn.actions[.click]!)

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

    store.dispatch(plusButton.actions[.click]!)
    let deactivateButton = findButton(store, titled: "Deactivate")!
    store.dispatch(deactivateButton.actions[.click]!)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    hosting.layoutSubtreeIfNeeded()
    check(!store.boolValue(for: ifNode, prop: .condition), "active should be false after Deactivate")

    print("PASS swiftui_backend: 28 view primitives, @Observable isolation, Slider/Picker/Progress, If, ForEach, and SwiftUI layout")
}

@main
enum TestsEntrypoint {
    @MainActor
    static func main() {
        runAllTests()
    }
}
