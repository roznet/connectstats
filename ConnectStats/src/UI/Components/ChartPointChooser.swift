//  MIT License
//
//  Created on 02/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//
import Foundation
import Charts
import SwiftUI

/// Something drawn in a chart that leads somewhere: the dot of an activity, the bar of a night.
struct ChartPoint: Identifiable, Equatable {
    /// What it opens: an activity id, a date.
    let id: String
    let x: Double
    let y: Double
    /// Which one it is: "3 Nov 2026 · Morning run".
    let title: String
    let value: String
}

/// Choosing among `ChartPoint`s too small to be buttons: a tap on the chart takes the nearest one,
/// circled, and a row under the chart names it and opens it. The row starts on the latest, so there is
/// always something to open, without the chart for VoiceOver (swipe up and down on the row).
struct ChartPointRow: View {
    /// Oldest first.
    let points: [ChartPoint]
    @Binding var selected: String?
    let open: (String) -> Void

    static func current(_ points: [ChartPoint], selected: String?) -> ChartPoint? {
        points.first { $0.id == selected } ?? points.last
    }

    var body: some View {
        if let point = Self.current(points, selected: selected) {
            Button { open(point.id) } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(point.title)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(point.value)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    NumberTapMark()
                }
                .font(.subheadline.monospacedDigit())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAdjustableAction { direction in
                guard let index = points.firstIndex(of: point) else { return }
                let next = direction == .increment ? index + 1 : index - 1
                if points.indices.contains(next) { selected = points[next].id }
            }
        }
    }
}

extension View {
    /// On a view that contains one chart: a tap chooses the nearest of `points`.
    /// - Parameter byX: the nearest day, whatever the height of the tap. Else the nearest dot around it.
    func choosesChartPoint(_ points: [ChartPoint], selected: Binding<String?>, byX: Bool) -> some View {
        modifier(ChartPointChooser(points: points, selected: selected, byX: byX))
    }

    /// On a view that contains one still chart: each column is a button.
    func chartColumns(_ columns: [ChartColumn], open: @escaping (ChartColumn) -> Void) -> some View {
        chartOverlay { proxy in
            GeometryReader { geo in
                if let frame = proxy.plotFrame.map({ geo[$0] }) {
                    ForEach(columns) { column in
                        if let low = proxy.position(forX: column.from), let high = proxy.position(forX: column.to), high > low {
                            Button { open(column) } label: { Color.clear.contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .frame(width: high - low, height: frame.height)
                                .position(x: frame.minX + (low + high) / 2, y: frame.midY)
                                .accessibilityLabel(column.label)
                                .accessibilityIdentifier("chartColumn-\(column.id)")
                        }
                    }
                }
            }
        }
    }
}

/// A bar that leads somewhere, over the whole height of the plot.
struct ChartColumn: Identifiable, Equatable {
    let id: Int
    let from: Double
    let to: Double
    let start: Date
    let label: String
}

private struct ChartPointChooser: ViewModifier {
    let points: [ChartPoint]
    @Binding var selected: String?
    let byX: Bool
    /// Where the chart drew its plot last: the tap comes later, after a zoom or a scroll.
    @State private var plot = Plot()

    private final class Plot {
        var proxy: ChartProxy?
        var frame: CGRect = .zero
    }

    /// Further than a finger from every dot is not a choice.
    private static let reach: CGFloat = 30

    func body(content: Content) -> some View {
        content
            .chartOverlay { proxy in
                GeometryReader { geo in
                    let frame = proxy.plotFrame.map { geo[$0] } ?? .zero
                    let _ = remember(proxy, frame)
                    if let point = ChartPointRow.current(points, selected: selected), let at = position(point, proxy, frame),
                       frame.insetBy(dx: -1, dy: -1).contains(at) {
                        Circle()
                            .strokeBorder(Theme.Color.accentInk, lineWidth: 2)
                            .frame(width: 14, height: 14)
                            .position(at)
                    }
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            // Beside the chart's own gestures: it scrolls, zooms and has a ruler
            .simultaneousGesture(SpatialTapGesture().onEnded { choose($0.location) })
    }

    private func remember(_ proxy: ChartProxy, _ frame: CGRect) {
        plot.proxy = proxy
        plot.frame = frame
    }

    private func position(_ point: ChartPoint, _ proxy: ChartProxy, _ frame: CGRect) -> CGPoint? {
        guard let x = proxy.position(forX: point.x), let y = proxy.position(forY: point.y) else { return nil }
        return CGPoint(x: frame.minX + x, y: frame.minY + y)
    }

    private func choose(_ tap: CGPoint) {
        guard let proxy = plot.proxy else { return }
        var best: (id: String, distance: CGFloat)?
        for point in points {
            guard let at = position(point, proxy, plot.frame), at.x >= plot.frame.minX - 1, at.x <= plot.frame.maxX + 1 else { continue }
            let distance = byX ? abs(at.x - tap.x) : hypot(at.x - tap.x, at.y - tap.y)
            if distance < best?.distance ?? .infinity { best = (point.id, distance) }
        }
        if let best, best.distance <= Self.reach {
            selected = best.id
        }
    }
}
