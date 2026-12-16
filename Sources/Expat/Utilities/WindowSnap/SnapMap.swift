import SwiftUI

/// A small map of the Mac's real displays on the Window Snap page. Hover a zone to see the layout it gives and
/// the shortcut for it; click it to watch a sample window take that place. Plain shapes, and nothing runs
/// unless the pointer is over it.
struct SnapMap: View {
    @ObservedObject var settings: WindowSnapSettings
    @State private var displays = ScreenGeometry.displays()
    @State private var hover: (display: Int, layout: SnapLayout)?
    /// The sample window: which display and which layout it is in; nil layout is its resting place.
    @State private var demo: (display: Int, layout: SnapLayout?) = (0, nil)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                let tiles = Self.fit(displays.map(\.frame), in: proxy.size)
                ZStack(alignment: .topLeading) {
                    ForEach(tiles.indices, id: \.self) { index in
                        tile(index, tiles[index])
                    }
                }
            }
            .frame(height: 150)
            Text(caption).font(.callout).foregroundStyle(hover == nil ? .secondary : .primary)
                .frame(maxWidth: .infinity, minHeight: 20)
                .animation(nil, value: hover?.layout)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            displays = ScreenGeometry.displays()
            demo = (0, nil)
        }
    }

    private var caption: String {
        guard let hover else { return "Hover a zone to preview it, click to try it" }
        return "\(hover.layout.label)   \(Self.shortcut(for: hover.layout, settings.modifiers))"
    }

    // MARK: - One display

    private func tile(_ index: Int, _ rect: CGRect) -> some View {
        let size = rect.size
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 7).fill(Theme.window)
            RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.55), lineWidth: 1.5)
            if let hover, hover.display == index {
                let box = hover.layout.frame(in: CGRect(origin: .zero, size: size)).insetBy(dx: 3, dy: 3)
                RoundedRectangle(cornerRadius: 5).fill(Theme.accent.opacity(0.22))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.accent, lineWidth: 1.5))
                    .frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
            }
            sample(index, size)
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point): hover = Self.layout(at: point, in: size).map { (index, $0) }
            case .ended: if hover?.display == index { hover = nil }
            }
        }
        .gesture(DragGesture(minimumDistance: 0).onEnded { value in
            guard let layout = Self.layout(at: value.location, in: size) else { return }
            let again = demo.display == index && demo.layout == layout
            withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)) {
                demo = (index, again ? nil : layout)
            }
        })
        .offset(x: rect.minX, y: rect.minY)
        .accessibilityElement()
        .accessibilityLabel("Display \(index + 1)")
    }

    /// The sample window, drawn only on the display it is in.
    @ViewBuilder
    private func sample(_ index: Int, _ size: CGSize) -> some View {
        if demo.display == index {
            let whole = CGRect(origin: .zero, size: size)
            let rest = CGRect(x: size.width * 0.27, y: size.height * 0.27, width: size.width * 0.46, height: size.height * 0.46)
            let box = (demo.layout.map { $0.frame(in: whole).insetBy(dx: 3, dy: 3) } ?? rest)
            RoundedRectangle(cornerRadius: 4).fill(Theme.accent)
                .overlay(alignment: .top) {
                    Capsule().fill(Color.white.opacity(0.55)).frame(height: 3).padding(.horizontal, 6).padding(.top, 4)
                }
                .frame(width: box.width, height: box.height)
                .offset(x: box.minX, y: box.minY)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Geometry

    /// The zone a point inside a drawn display stands for. Wider than the real ones, to be easy to hit.
    static func layout(at point: CGPoint, in size: CGSize) -> SnapLayout? {
        guard size.width > 0, size.height > 0 else { return nil }
        let x = point.x / size.width, y = point.y / size.height
        let side = 0.28, edge = 0.24
        if x < side, y < side { return .topLeft }
        if x >= 1 - side, y < side { return .topRight }
        if x < side, y >= 1 - side { return .bottomLeft }
        if x >= 1 - side, y >= 1 - side { return .bottomRight }
        if y < edge { return .fill }
        if x < side { return .left }
        if x >= 1 - side { return .right }
        return nil
    }

    /// The displays' frames scaled to fit `size`, in the same arrangement, with room between and around.
    static func fit(_ frames: [CGRect], in size: CGSize) -> [CGRect] {
        guard let first = frames.first else { return [] }
        let all = frames.dropFirst().reduce(first) { $0.union($1) }
        guard all.width > 0, all.height > 0 else { return [] }
        let margin: CGFloat = 6
        let scale = min((size.width - margin * 2) / all.width, (size.height - margin * 2) / all.height)
        let used = CGSize(width: all.width * scale, height: all.height * scale)
        let origin = CGPoint(x: (size.width - used.width) / 2, y: (size.height - used.height) / 2)
        return frames.map {
            CGRect(x: origin.x + ($0.minX - all.minX) * scale + 2, y: origin.y + ($0.minY - all.minY) * scale + 2,
                   width: $0.width * scale - 4, height: $0.height * scale - 4)
        }
    }

    /// The keys that give a layout. Quarters take two presses: a half first, then up or down.
    static func shortcut(for layout: SnapLayout, _ modifiers: WindowSnapSettings.Modifiers) -> String {
        let keys = modifiers.label
        switch layout {
        case .fill: return "\(keys)↑"
        case .left: return "\(keys)←"
        case .right: return "\(keys)→"
        case .topLeft: return "\(keys)← then ↑"
        case .topRight: return "\(keys)→ then ↑"
        case .bottomLeft: return "\(keys)← then ↓"
        case .bottomRight: return "\(keys)→ then ↓"
        }
    }
}
