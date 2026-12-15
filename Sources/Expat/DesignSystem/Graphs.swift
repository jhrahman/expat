import SwiftUI

/// A small history graph: the newest value at the right edge.
struct Sparkline: View {
    let values: [Double]
    /// How many values fill the width.
    let capacity: Int
    /// The value at the top edge; nil scales to the largest one shown.
    var ceiling: Double?
    var color = Theme.accent

    var body: some View {
        GeometryReader { space in
            let top = max(ceiling ?? (values.max() ?? 0), 0.000_001)
            let step = space.size.width / CGFloat(max(capacity - 1, 1))
            let points = values.suffix(capacity).enumerated().map { i, value in
                CGPoint(x: space.size.width - CGFloat(min(values.count, capacity) - 1 - i) * step,
                        y: 1 + (space.size.height - 2) * (1 - CGFloat(min(value / top, 1))))
            }
            if points.count > 1 {
                Path { path in
                    path.addLines(points)
                    path.addLine(to: CGPoint(x: points[points.count - 1].x, y: space.size.height))
                    path.addLine(to: CGPoint(x: points[0].x, y: space.size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                Path { $0.addLines(points) }.stroke(color, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Bars of stacked amounts, one for each period, with the period under it. Hovering one reports it.
struct BarChart: View {
    struct Bar: Identifiable, Equatable {
        let id: String
        let label: String
        /// Stacked from the bottom, in the order of `colors`.
        let parts: [Double]
        var total: Double { parts.reduce(0, +) }
    }

    let bars: [Bar]
    let colors: [Color]
    /// A label under every n-th bar, so a month of days stays readable.
    var labelEvery = 1
    @Binding var hovered: String?

    var body: some View {
        let top = max(bars.map(\.total).max() ?? 0, 1)
        VStack(spacing: 4) {
            GeometryReader { space in
                HStack(alignment: .bottom, spacing: bars.count > 20 ? 2 : 6) {
                    ForEach(bars) { bar in
                        VStack(spacing: 0) {
                            ForEach(Array(bar.parts.enumerated().reversed()), id: \.offset) { index, part in
                                if part > 0 {
                                    Rectangle().fill(colors[index % colors.count])
                                        .frame(height: max(2, space.size.height * CGFloat(part / top)))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .opacity(hovered == nil || hovered == bar.id ? 1 : 0.45)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point):
                        guard !bars.isEmpty else { return }
                        let index = min(max(Int(point.x / space.size.width * CGFloat(bars.count)), 0), bars.count - 1)
                        if hovered != bars[index].id { hovered = bars[index].id }
                    case .ended:
                        hovered = nil
                    }
                }
            }
            HStack(spacing: bars.count > 20 ? 2 : 6) {
                ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                    Text(index % max(labelEvery, 1) == 0 ? bar.label : "").font(.system(size: 9)).foregroundStyle(.secondary)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bar chart of \(bars.count) periods")
    }
}
