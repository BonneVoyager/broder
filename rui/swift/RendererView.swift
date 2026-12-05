import AppKit
import SwiftUI

public struct ReactiveRootView: View {
    public let store: ReactiveStore

    public init(store: ReactiveStore) {
        self.store = store
    }

    public var body: some View {
        if store.rootId != 0 {
            ReactiveNodeView(store: store, nodeId: store.rootId)
        } else {
            EmptyView()
        }
    }
}

private struct ReactiveNodeView: View {
    let store: ReactiveStore
    let nodeId: UInt64

    var body: some View {
        if let node = store.node(for: nodeId) {
            if store.boolValue(for: node, prop: .visible, default: true) {
                content(for: node)
                    .modifier(NodeStyleModifier(store: store, node: node))
            }
        }
    }

    @ViewBuilder
    private func content(for node: ReactiveNode) -> some View {
        switch node.kind {
        case .column:
            ColumnNodeView(store: store, node: node)
        case .row:
            RowNodeView(store: store, node: node)
        case .stack:
            StackNodeView(store: store, node: node)
        case .scroll:
            ScrollNodeView(store: store, node: node)
        case .lazyColumn:
            LazyColumnNodeView(store: store, node: node)
        case .lazyRow:
            LazyRowNodeView(store: store, node: node)
        case .grid:
            GridNodeView(store: store, node: node)
        case .card:
            CardNodeView(store: store, node: node)
        case .section:
            SectionNodeView(store: store, node: node)
        case .divider:
            Divider()
        case .spacer:
            Spacer()
        case .text:
            TextNodeView(store: store, node: node)
        case .icon:
            IconNodeView(store: store, node: node)
        case .image:
            ImageNodeView(store: store, node: node)
        case .label:
            LabelNodeView(store: store, node: node)
        case .badge:
            BadgeNodeView(store: store, node: node)
        case .progress:
            ProgressNodeView(store: store, node: node)
        case .button:
            ButtonNodeView(store: store, node: node)
        case .link:
            LinkNodeView(store: store, node: node)
        case .textField:
            TextFieldNodeView(store: store, node: node)
        case .secureField:
            SecureFieldNodeView(store: store, node: node)
        case .textEditor:
            TextEditorNodeView(store: store, node: node)
        case .toggle:
            ToggleNodeView(store: store, node: node)
        case .slider:
            SliderNodeView(store: store, node: node)
        case .stepper:
            StepperNodeView(store: store, node: node)
        case .picker:
            PickerNodeView(store: store, node: node)
        case .pickerOption:
            EmptyView()
        case .contextMenu:
            ContextMenuNodeView(store: store, node: node)
        case .menuItem:
            MenuItemNodeView(store: store, node: node)
        case .ifNode:
            IfNodeView(store: store, node: node)
        case .forEach:
            ForEachNodeView(store: store, node: node)
        }
    }
}

private struct NodeStyleModifier: ViewModifier {
    let store: ReactiveStore
    let node: ReactiveNode

    func body(content: Content) -> some View {
        let padding = CGFloat(store.doubleValue(for: node, prop: .padding, default: 0))
        let paddingH = CGFloat(store.doubleValue(for: node, prop: .paddingH, default: 0))
        let paddingV = CGFloat(store.doubleValue(for: node, prop: .paddingV, default: 0))
        let surface = ReactiveSurface(rawValue: store.intValue(for: node, prop: .background, default: ReactiveSurface.none.rawValue)) ?? .none
        let cornerRadius = CGFloat(store.doubleValue(for: node, prop: .cornerRadius, default: 0))
        let borderOpacity = store.doubleValue(for: node, prop: .borderOpacity, default: 0)
        let borderWidth = CGFloat(store.doubleValue(for: node, prop: .borderWidth, default: 0))
        let borderColorRaw = store.intValue(for: node, prop: .borderColor, default: ReactiveColor.primary.rawValue)
        let underline = store.boolValue(for: node, prop: .underline, default: false)
        let clipCircle = store.boolValue(for: node, prop: .clipCircle, default: false)
        let contentShapeRect = store.boolValue(for: node, prop: .contentShapeRect, default: false)
        let scale = CGFloat(store.doubleValue(for: node, prop: .scale, default: 1))
        let opacity = store.doubleValue(for: node, prop: .opacity, default: 1)
        let animated = store.boolValue(for: node, prop: .animated, default: false)
        let tooltip = store.stringValue(for: node, prop: .tooltip)
        let a11yLabel = store.stringValue(for: node, prop: .accessibilityLabel)
        let anchorId = store.optionalInt(for: node, prop: .anchorId)
        let trackHover = node.hasProp(.hovered) || node.actions[.hover] != nil

        let width = resolveDimension(store.optionalDouble(for: node, prop: .width))
        let height = resolveDimension(store.optionalDouble(for: node, prop: .height))
        let minWidth = resolveDimension(store.optionalDouble(for: node, prop: .minWidth))
        let maxWidth = resolveDimension(store.optionalDouble(for: node, prop: .maxWidth))
        let minHeight = resolveDimension(store.optionalDouble(for: node, prop: .minHeight))
        let maxHeight = resolveDimension(store.optionalDouble(for: node, prop: .maxHeight))
        let frameAlign = resolveBoxAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))

        let insets = EdgeInsets(
            top: padding + paddingV,
            leading: padding + paddingH,
            bottom: padding + paddingV,
            trailing: padding + paddingH
        )
        let padded = content.padding(insets)
        let sized = applyFrame(
            padded,
            width: width,
            height: height,
            minWidth: minWidth,
            maxWidth: maxWidth,
            minHeight: minHeight,
            maxHeight: maxHeight,
            alignment: node.hasProp(.alignment) ? frameAlign : .center
        )
        let decorated = sized
            .background {
                if surface != .none {
                    if clipCircle {
                        Circle().fill(resolveSurface(surface))
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(resolveSurface(surface))
                    }
                }
            }
            .overlay {
                if borderOpacity > 0 || borderWidth > 0 {
                    let strokeColor = resolveForegroundColor(borderColorRaw)
                        .opacity(borderOpacity > 0 ? borderOpacity : 1)
                    let lineWidth = borderWidth > 0 ? borderWidth : 1
                    if clipCircle {
                        Circle().strokeBorder(strokeColor, lineWidth: lineWidth)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(strokeColor, lineWidth: lineWidth)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if underline {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(height: 2.5)
                        .padding(.horizontal, 10)
                }
            }
        let clipped = applyClipAndHitShape(decorated, clipCircle: clipCircle, contentShapeRect: contentShapeRect)
            .scaleEffect(scale)
            .opacity(opacity)
        let animatedView = applyAnimation(clipped, enabled: animated, surface: surface, scale: scale, opacity: opacity)
        let hoveredView = applyHover(animatedView, enabled: trackHover)
        let anchoredView = applyAnchor(hoveredView, anchorId: anchorId)

        if !tooltip.isEmpty && !a11yLabel.isEmpty {
            anchoredView.help(tooltip).accessibilityLabel(a11yLabel)
        } else if !tooltip.isEmpty {
            anchoredView.help(tooltip)
        } else if !a11yLabel.isEmpty {
            anchoredView.accessibilityLabel(a11yLabel)
        } else {
            anchoredView
        }
    }

    @ViewBuilder
    private func applyFrame<V: View>(
        _ view: V,
        width: CGFloat?,
        height: CGFloat?,
        minWidth: CGFloat?,
        maxWidth: CGFloat?,
        minHeight: CGFloat?,
        maxHeight: CGFloat?,
        alignment: Alignment
    ) -> some View {
        let flexApplied = (minWidth != nil || maxWidth != nil || minHeight != nil || maxHeight != nil)
        if flexApplied && (width != nil || height != nil) {
            view
                .frame(minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignment: alignment)
                .frame(width: width, height: height, alignment: alignment)
        } else if width != nil || height != nil {
            view.frame(width: width, height: height, alignment: alignment)
        } else if flexApplied {
            view.frame(minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignment: alignment)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyClipAndHitShape<V: View>(_ view: V, clipCircle: Bool, contentShapeRect: Bool) -> some View {
        if clipCircle && contentShapeRect {
            view.clipShape(Circle()).contentShape(Circle())
        } else if clipCircle {
            view.clipShape(Circle())
        } else if contentShapeRect {
            view.contentShape(Rectangle())
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyAnimation<V: View>(_ view: V, enabled: Bool, surface: ReactiveSurface, scale: CGFloat, opacity: Double) -> some View {
        if enabled {
            view
                .animation(.snappy(duration: 0.16), value: surface)
                .animation(.snappy(duration: 0.16), value: scale)
                .animation(.snappy(duration: 0.16), value: opacity)
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyHover<V: View>(_ view: V, enabled: Bool) -> some View {
        if enabled {
            view.onHover { inside in
                if let sigId = node.boundProps[.hovered] {
                    store.setBool(signalId: sigId, value: inside)
                }
                if let actionId = node.actions[.hover], actionId != 0 {
                    store.dispatch(actionId, payload: [inside ? 1 : 0])
                }
            }
        } else {
            view
        }
    }

    @ViewBuilder
    private func applyAnchor<V: View>(_ view: V, anchorId: Int64?) -> some View {
        if let anchorId {
            view.id(anchorId)
        } else {
            view
        }
    }
}

private struct ColumnNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let alignment = resolveHorizontalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))
        VStack(alignment: alignment, spacing: spacing) {
            ForEach(node.children, id: \.self) { childId in
                ReactiveNodeView(store: store, nodeId: childId)
            }
        }
    }
}

private struct RowNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let alignment = resolveVerticalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))
        HStack(alignment: alignment, spacing: spacing) {
            ForEach(node.children, id: \.self) { childId in
                ReactiveNodeView(store: store, nodeId: childId)
            }
        }
    }
}

private struct StackNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let alignment = resolveBoxAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))
        ZStack(alignment: alignment) {
            ForEach(node.children, id: \.self) { childId in
                ReactiveNodeView(store: store, nodeId: childId)
            }
        }
    }
}

private struct ScrollNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let axis = ReactiveAxis(rawValue: store.intValue(for: node, prop: .axis, default: ReactiveAxis.vertical.rawValue)) ?? .vertical
        let showsIndicators = store.boolValue(for: node, prop: .showsIndicators, default: true)
        let scrollTarget = store.optionalInt(for: node, prop: .scrollTo)
        let axes: Axis.Set = switch axis {
        case .vertical: .vertical
        case .horizontal: .horizontal
        case .both: [.vertical, .horizontal]
        }
        ScrollViewReader { proxy in
            ScrollView(axes, showsIndicators: showsIndicators) {
                if axis == .horizontal {
                    HStack(alignment: .center, spacing: 0) {
                        ForEach(node.children, id: \.self) { childId in
                            ReactiveNodeView(store: store, nodeId: childId)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(node.children, id: \.self) { childId in
                            ReactiveNodeView(store: store, nodeId: childId)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .onChange(of: scrollTarget) { _, target in
                if let target, target >= 0 {
                    proxy.scrollTo(target)
                }
            }
            .onAppear {
                if let scrollTarget, scrollTarget >= 0 {
                    proxy.scrollTo(scrollTarget)
                }
            }
        }
    }
}

private struct LazyColumnNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let alignment = resolveHorizontalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))
        LazyVStack(alignment: alignment, spacing: spacing) {
            ForEach(node.children, id: \.self) { childId in
                ReactiveNodeView(store: store, nodeId: childId)
            }
        }
    }
}

private struct LazyRowNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let alignment = resolveVerticalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.center.rawValue))
        LazyHStack(alignment: alignment, spacing: spacing) {
            ForEach(node.children, id: \.self) { childId in
                ReactiveNodeView(store: store, nodeId: childId)
            }
        }
    }
}

private struct GridNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let count = max(1, Int(store.intValue(for: node, prop: .columns, default: 2)))
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 8))
        let alignment = resolveHorizontalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: Alignment(horizontal: alignment, vertical: .top)), count: count)
        LazyVGrid(columns: gridColumns, alignment: alignment, spacing: spacing) {
            ForEach(node.children, id: \.self) { childId in
                ReactiveNodeView(store: store, nodeId: childId)
            }
        }
    }
}

private struct CardNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let title = store.stringValue(for: node, prop: .text)
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 10))
        let alignment = resolveHorizontalAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))

        GroupBox {
            VStack(alignment: alignment, spacing: spacing) {
                ForEach(node.children, id: \.self) { childId in
                    ReactiveNodeView(store: store, nodeId: childId)
                }
            }
            .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .top))
            .padding(4)
        } label: {
            if !title.isEmpty {
                Text(title).font(.headline)
            }
        }
    }
}

private struct SectionNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let title = store.stringValue(for: node, prop: .text)
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 8))

        if node.hasProp(.expanded) {
            let expandedBinding = Binding<Bool>(
                get: { store.boolValue(for: node, prop: .expanded, default: true) },
                set: { newValue in
                    if let sigId = node.boundProps[.expanded] {
                        store.setBool(signalId: sigId, value: newValue)
                    }
                }
            )
            DisclosureGroup(isExpanded: expandedBinding) {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(node.children, id: \.self) { childId in
                        ReactiveNodeView(store: store, nodeId: childId)
                    }
                }
                .padding(.top, 4)
            } label: {
                Text(title).font(.headline)
            }
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                ForEach(node.children, id: \.self) { childId in
                    ReactiveNodeView(store: store, nodeId: childId)
                }
            }
        }
    }
}

private struct TextNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let size = CGFloat(store.doubleValue(for: node, prop: .fontSize, default: 13))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .fontWeight, default: ReactiveFontWeight.regular.rawValue))
        let color = resolveForegroundColor(store.intValue(for: node, prop: .color, default: ReactiveColor.primary.rawValue))
        let monospaced = store.boolValue(for: node, prop: .monospaced, default: false)
        let selectable = store.boolValue(for: node, prop: .selectable, default: false)
        let lineLimit = store.optionalInt(for: node, prop: .lineLimit).map { Int($0) }
        let alignment = resolveTextAlignment(store.intValue(for: node, prop: .alignment, default: ReactiveAlignment.leading.rawValue))

        let styled = Text(text)
            .font(.system(size: size, weight: weight, design: monospaced ? .monospaced : .default))
            .foregroundStyle(color)
            .multilineTextAlignment(alignment)
            .lineLimit(lineLimit)

        if selectable {
            styled.textSelection(.enabled)
        } else {
            styled
        }
    }
}

private struct IconNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let symbol = store.stringValue(for: node, prop: .icon)
        let size = CGFloat(store.doubleValue(for: node, prop: .fontSize, default: 16))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .fontWeight, default: ReactiveFontWeight.regular.rawValue))
        let color = resolveForegroundColor(store.intValue(for: node, prop: .color, default: ReactiveColor.primary.rawValue))
        Image(systemName: symbol)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
    }
}

private struct ImageNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let data = store.bytesValue(for: node, prop: .imageData)
        let fallbackSymbol = store.stringValue(for: node, prop: .icon)
        let size = CGFloat(store.doubleValue(for: node, prop: .fontSize, default: 16))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .fontWeight, default: ReactiveFontWeight.regular.rawValue))
        let color = resolveForegroundColor(store.intValue(for: node, prop: .color, default: ReactiveColor.primary.rawValue))

        if !data.isEmpty, let nsImage = NSImage(data: data) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else if !fallbackSymbol.isEmpty {
            Image(systemName: fallbackSymbol)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }
}

private struct LabelNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let symbol = store.stringValue(for: node, prop: .icon)
        let size = CGFloat(store.doubleValue(for: node, prop: .fontSize, default: 13))
        let weight = resolveFontWeight(store.intValue(for: node, prop: .fontWeight, default: ReactiveFontWeight.regular.rawValue))
        let color = resolveForegroundColor(store.intValue(for: node, prop: .color, default: ReactiveColor.primary.rawValue))
        Label(text, systemImage: symbol)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
    }
}

private struct BadgeNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let color = resolveForegroundColor(store.intValue(for: node, prop: .color, default: ReactiveColor.accent.rawValue))
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

private struct RingSpinnerView: View {
    let indeterminate: Bool
    let fraction: Double
    let color: Color

    var body: some View {
        let live = indeterminate && (NSApp?.isActive == true) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if live {
            TimelineView(.animation) { context in
                let angle = (context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9) * 360.0 - 90.0
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.16), lineWidth: 1.5)
                    Circle()
                        .trim(from: 0, to: 0.72)
                        .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(angle))
                }
                .padding(0.75)
            }
        } else {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.16), lineWidth: 1.5)
                Circle()
                    .trim(from: 0, to: indeterminate ? 0.72 : CGFloat(fraction))
                    .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(0.75)
        }
    }
}

private struct ProgressNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let indeterminate = store.boolValue(for: node, prop: .indeterminate, default: false)
        let fraction = max(0, min(1, store.doubleValue(for: node, prop: .fraction, default: 0)))
        let text = store.stringValue(for: node, prop: .text)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .controlStyle, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let ringColor = resolveForegroundColor(store.intValue(for: node, prop: .color, default: ReactiveColor.accent.rawValue))

        if style == .ring {
            RingSpinnerView(indeterminate: indeterminate, fraction: fraction, color: ringColor)
        } else {
            applyProgressStyle(style) {
                if indeterminate {
                    if text.isEmpty {
                        ProgressView()
                    } else {
                        ProgressView(text)
                    }
                } else {
                    if text.isEmpty {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView(text, value: fraction)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func applyProgressStyle<V: View>(_ style: ReactiveControlStyle, @ViewBuilder content: () -> V) -> some View {
        if style == .circular {
            content().progressViewStyle(.circular)
        } else {
            content().progressViewStyle(.linear)
        }
    }
}

private struct ButtonNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let title = store.stringValue(for: node, prop: .text)
        let icon = store.stringValue(for: node, prop: .icon)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let color = ReactiveColor(rawValue: store.intValue(for: node, prop: .color, default: ReactiveColor.primary.rawValue)) ?? .primary
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .controlStyle, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let spacing = CGFloat(store.doubleValue(for: node, prop: .spacing, default: 0))
        let actionId = node.actions[.click] ?? 0
        let role: ButtonRole? = (color == .destructive) ? .destructive : nil

        let button = Button(role: role) {
            store.dispatch(actionId)
        } label: {
            if !node.children.isEmpty {
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(node.children, id: \.self) { childId in
                        ReactiveNodeView(store: store, nodeId: childId)
                    }
                }
                .contentShape(Rectangle())
            } else if !icon.isEmpty && !title.isEmpty {
                Label(title, systemImage: icon)
            } else if !icon.isEmpty {
                Image(systemName: icon)
                    .foregroundStyle(resolveForegroundColor(color.rawValue))
            } else {
                Text(title)
            }
        }
        .disabled(!enabled)
        .tint(color == .accent ? .accentColor : nil)

        applyButtonStyle(button, style: style)
    }

    @ViewBuilder
    private func applyButtonStyle<V: View>(_ view: V, style: ReactiveControlStyle) -> some View {
        switch style {
        case .prominent:
            view.buttonStyle(.borderedProminent)
        case .bordered:
            view.buttonStyle(.bordered)
        case .plain:
            view.buttonStyle(.plain)
        default:
            view
        }
    }
}

private struct LinkNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let text = store.stringValue(for: node, prop: .text)
        let urlString = store.stringValue(for: node, prop: .url)
        let actionId = node.actions[.click] ?? 0

        if actionId != 0 {
            Button(text) {
                store.dispatch(actionId)
            }
            .buttonStyle(.link)
        } else if let url = URL(string: urlString) {
            Link(text.isEmpty ? urlString : text, destination: url)
        } else {
            Text(text).foregroundStyle(.tint)
        }
    }
}

private struct TextFieldNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let placeholder = store.stringValue(for: node, prop: .placeholder)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let submitAction = node.actions[.submit] ?? 0
        let binding = Binding<String>(
            get: { store.stringValue(for: node, prop: .text) },
            set: { newValue in
                if let sigId = node.boundProps[.text] {
                    store.setString(signalId: sigId, value: newValue)
                }
            }
        )

        TextField(placeholder, text: binding)
            .textFieldStyle(.roundedBorder)
            .disabled(!enabled)
            .onSubmit {
                if submitAction != 0 {
                    store.dispatch(submitAction)
                }
            }
    }
}

private struct SecureFieldNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let placeholder = store.stringValue(for: node, prop: .placeholder)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let submitAction = node.actions[.submit] ?? 0
        let binding = Binding<String>(
            get: { store.stringValue(for: node, prop: .text) },
            set: { newValue in
                if let sigId = node.boundProps[.text] {
                    store.setString(signalId: sigId, value: newValue)
                }
            }
        )

        SecureField(placeholder, text: binding)
            .textFieldStyle(.roundedBorder)
            .disabled(!enabled)
            .onSubmit {
                if submitAction != 0 {
                    store.dispatch(submitAction)
                }
            }
    }
}

private struct TextEditorNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let monospaced = store.boolValue(for: node, prop: .monospaced, default: false)
        let binding = Binding<String>(
            get: { store.stringValue(for: node, prop: .text) },
            set: { newValue in
                if let sigId = node.boundProps[.text] {
                    store.setString(signalId: sigId, value: newValue)
                }
            }
        )

        TextEditor(text: binding)
            .font(.system(size: 13, design: monospaced ? .monospaced : .default))
            .disabled(!enabled)
    }
}

private struct ToggleNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let label = store.stringValue(for: node, prop: .text)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .controlStyle, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let binding = Binding<Bool>(
            get: { store.boolValue(for: node, prop: .checked) },
            set: { newValue in
                if let sigId = node.boundProps[.checked] {
                    store.setBool(signalId: sigId, value: newValue)
                }
            }
        )

        let toggle = Toggle(label, isOn: binding).disabled(!enabled)
        switch style {
        case .switchStyle:
            toggle.toggleStyle(.switch)
        case .checkbox:
            toggle.toggleStyle(.checkbox)
        default:
            toggle
        }
    }
}

private struct SliderNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let minVal = store.doubleValue(for: node, prop: .minF64, default: 0)
        let maxVal = max(minVal + 0.0001, store.doubleValue(for: node, prop: .maxF64, default: 1))
        let step = store.doubleValue(for: node, prop: .stepF64, default: 0)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let binding = Binding<Double>(
            get: { store.doubleValue(for: node, prop: .valueF64, default: minVal) },
            set: { newValue in
                if let sigId = node.boundProps[.valueF64] {
                    store.setDouble(signalId: sigId, value: newValue)
                }
            }
        )

        if step > 0 {
            Slider(value: binding, in: minVal...maxVal, step: step).disabled(!enabled)
        } else {
            Slider(value: binding, in: minVal...maxVal).disabled(!enabled)
        }
    }
}

private struct StepperNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let label = store.stringValue(for: node, prop: .text)
        let minVal = store.intValue(for: node, prop: .minI64, default: Int64.min / 2)
        let maxVal = max(minVal, store.intValue(for: node, prop: .maxI64, default: Int64.max / 2))
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let binding = Binding<Int64>(
            get: { store.intValue(for: node, prop: .valueI64, default: minVal) },
            set: { newValue in
                if let sigId = node.boundProps[.valueI64] {
                    store.setInt(signalId: sigId, value: newValue)
                }
            }
        )

        Stepper(label, value: binding, in: minVal...maxVal)
            .disabled(!enabled)
    }
}

private struct PickerNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let label = store.stringValue(for: node, prop: .text)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let style = ReactiveControlStyle(rawValue: store.intValue(for: node, prop: .controlStyle, default: ReactiveControlStyle.automatic.rawValue)) ?? .automatic
        let binding = Binding<Int64>(
            get: { store.intValue(for: node, prop: .valueI64, default: 0) },
            set: { newValue in
                if let sigId = node.boundProps[.valueI64] {
                    store.setInt(signalId: sigId, value: newValue)
                }
            }
        )

        let picker = Picker(label, selection: binding) {
            ForEach(node.children, id: \.self) { optionId in
                if let opt = store.node(for: optionId), opt.kind == .pickerOption {
                    let title = store.stringValue(for: opt, prop: .text)
                    let icon = store.stringValue(for: opt, prop: .icon)
                    let tagVal = store.intValue(for: opt, prop: .tag, default: 0)
                    if icon.isEmpty {
                        Text(title).tag(tagVal)
                    } else {
                        Label(title, systemImage: icon).tag(tagVal)
                    }
                }
            }
        }
        .disabled(!enabled)

        switch style {
        case .segmented:
            picker.pickerStyle(.segmented)
        case .plain:
            picker.pickerStyle(.radioGroup)
        default:
            picker.pickerStyle(.menu)
        }
    }
}

private struct ContextMenuNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        if node.thenBranch != 0 {
            ReactiveNodeView(store: store, nodeId: node.thenBranch)
                .contextMenu {
                    ForEach(node.children, id: \.self) { itemId in
                        if let item = store.node(for: itemId), store.boolValue(for: item, prop: .visible, default: true) {
                            if item.kind == .divider {
                                Divider()
                            } else if item.kind == .menuItem {
                                MenuItemNodeView(store: store, node: item)
                            }
                        }
                    }
                }
        }
    }
}

private struct MenuItemNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        let title = store.stringValue(for: node, prop: .text)
        let icon = store.stringValue(for: node, prop: .icon)
        let enabled = store.boolValue(for: node, prop: .enabled, default: true)
        let checked = store.boolValue(for: node, prop: .checked, default: false)
        let color = ReactiveColor(rawValue: store.intValue(for: node, prop: .color, default: ReactiveColor.primary.rawValue)) ?? .primary
        let actionId = node.actions[.click] ?? 0
        let role: ButtonRole? = (color == .destructive) ? .destructive : nil
        let effectiveIcon = checked ? "checkmark" : icon

        Button(role: role) {
            store.dispatch(actionId)
        } label: {
            if !effectiveIcon.isEmpty {
                Label(title, systemImage: effectiveIcon)
            } else {
                Text(title)
            }
        }
        .disabled(!enabled)
    }
}

private struct IfNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        if store.boolValue(for: node, prop: .condition, default: false) {
            if node.thenBranch != 0 {
                ReactiveNodeView(store: store, nodeId: node.thenBranch)
            }
        } else {
            if node.elseBranch != 0 {
                ReactiveNodeView(store: store, nodeId: node.elseBranch)
            }
        }
    }
}

private struct ForEachNodeView: View {
    let store: ReactiveStore
    let node: ReactiveNode

    var body: some View {
        ForEach(node.children, id: \.self) { childId in
            ReactiveNodeView(store: store, nodeId: childId)
        }
    }
}

private func resolveDimension(_ raw: Double?) -> CGFloat? {
    guard let raw else { return nil }
    return raw < 0 ? .infinity : CGFloat(raw)
}

private func resolveHorizontalAlignment(_ raw: Int64) -> HorizontalAlignment {
    switch ReactiveAlignment(rawValue: raw) ?? .leading {
    case .center: return .center
    case .trailing: return .trailing
    case .leading: return .leading
    }
}

private func resolveVerticalAlignment(_ raw: Int64) -> VerticalAlignment {
    switch ReactiveAlignment(rawValue: raw) ?? .center {
    case .leading: return .top
    case .trailing: return .bottom
    case .center: return .center
    }
}

private func resolveBoxAlignment(_ raw: Int64) -> Alignment {
    switch ReactiveAlignment(rawValue: raw) ?? .center {
    case .leading: return .leading
    case .trailing: return .trailing
    case .center: return .center
    }
}

private func resolveTextAlignment(_ raw: Int64) -> TextAlignment {
    switch ReactiveAlignment(rawValue: raw) ?? .leading {
    case .center: return .center
    case .trailing: return .trailing
    case .leading: return .leading
    }
}

private func resolveFontWeight(_ raw: Int64) -> Font.Weight {
    switch ReactiveFontWeight(rawValue: raw) ?? .regular {
    case .medium: return .medium
    case .semibold: return .semibold
    case .bold: return .bold
    case .regular: return .regular
    }
}

private func resolveForegroundColor(_ raw: Int64) -> Color {
    switch ReactiveColor(rawValue: raw) ?? .primary {
    case .secondary: return .secondary
    case .accent: return .accentColor
    case .destructive: return .red
    case .success: return .green
    case .warning: return .orange
    case .onAccent: return .white
    case .onContrast: return Color(white: 0.08)
    case .privateAccent: return Color(red: 0.62, green: 0.42, blue: 0.92)
    case .primary: return .primary
    }
}

private func dynamicNSColor(_ build: @escaping (Bool) -> NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        let match = appearance.bestMatch(from: [.darkAqua, .aqua])
        return build(match == .darkAqua)
    })
}

private func resolveSurface(_ surface: ReactiveSurface) -> Color {
    switch surface {
    case .none:
        return .clear
    case .window:
        return Color(nsColor: .windowBackgroundColor)
    case .card:
        return Color(nsColor: .controlBackgroundColor)
    case .subtle:
        return Color.primary.opacity(0.05)
    case .accent:
        return Color.accentColor.opacity(0.12)
    case .destructive:
        return Color.red.opacity(0.12)
    case .hover:
        return Color.primary.opacity(0.08)
    case .selection:
        return Color.primary.opacity(0.12)
    case .keycap:
        return Color.primary.opacity(0.06)
    case .glass:
        return dynamicNSColor { dark in
            NSColor.windowBackgroundColor.blended(withFraction: dark ? 0.22 : 0.18, of: .labelColor) ?? .windowBackgroundColor
        }
    case .soft:
        return dynamicNSColor { dark in
            let neutral = NSColor(calibratedWhite: dark ? 0.76 : 0.88, alpha: 1)
            return neutral.blended(withFraction: 0.06, of: .windowBackgroundColor) ?? neutral
        }
    case .contrast:
        return Color(white: 0.96)
    case .filled:
        return Color(red: 0.12, green: 0.40, blue: 0.86)
    case .privateSelected:
        return Color(red: 0.34, green: 0.20, blue: 0.54).opacity(0.62)
    case .privateInactive:
        return Color(red: 0.34, green: 0.20, blue: 0.54).opacity(0.24)
    }
}
