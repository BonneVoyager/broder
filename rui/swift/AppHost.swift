import AppKit
import SwiftUI

@MainActor
final class RuiHostingView: NSHostingView<ReactiveRootView> {
    let store: ReactiveStore

    init(runtime: OpaquePointer) {
        let store = ReactiveStore(runtime: runtime, ownsRuntime: false)
        self.store = store
        super.init(rootView: ReactiveRootView(store: store))
        self.sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @available(*, unavailable)
    required init(rootView: ReactiveRootView) {
        fatalError("init(rootView:) is not supported")
    }

    func sync() {
        store.drainUpdates()
    }

    func detach() {
        store.detach()
    }
}

@_cdecl("rui_swift_host_create")
@MainActor
public func rui_swift_host_create(_ runtime: OpaquePointer) -> UnsafeMutableRawPointer {
    let view = RuiHostingView(runtime: runtime)
    return Unmanaged.passRetained(view).toOpaque()
}

@_cdecl("rui_swift_host_sync")
@MainActor
public func rui_swift_host_sync(_ host: UnsafeMutableRawPointer) {
    let view = Unmanaged<RuiHostingView>.fromOpaque(host).takeUnretainedValue()
    view.sync()
}

@_cdecl("rui_swift_host_detach")
@MainActor
public func rui_swift_host_detach(_ host: UnsafeMutableRawPointer) {
    let view = Unmanaged<RuiHostingView>.fromOpaque(host).takeUnretainedValue()
    view.detach()
}
