//  MIT License
//
//  Created on 25/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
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

import Charts
import SwiftUI

/// The cards of Health in the Stats tab.
///
/// Every average is ours and says so, with the number of nights: never Garmin's "HRV Status". No
/// good or bad colour on HRV or resting HR.
struct HealthStatsView: View {
    let store: HealthStatsStore
    var openDay: (String) -> Void = { _ in }
    var openNumber: (NumberRef) -> Void = { _ in }
    @State private var night: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let model = store.model {
                if let sleep = model.sleep {
                    HealthStatsCard(id: "healthStatsSleep", title: L10n.string("ui.healthstats.sleep"), caption: sleep.caption, headline: sleep.headline) {
                        SleepBars(sleep: sleep, axis: model.axis, night: $night)
                    } footer: {
                        ChartPointRow(points: sleep.points, selected: $night, open: openDay)
                            .accessibilityIdentifier("healthStatsSleepDay")
                    }
                }
                HealthTrendCards(model: model, openDay: openDay)
                if model.isEmpty {
                    DetailCard {
                        Text(L10n.string("ui.healthstats.empty"))
                            .font(Theme.Font.summaryEmpty)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
            }
            if let weight = store.weight {
                if let number = weight.number {
                    Button { openNumber(number) } label: { weightCard(weight) }
                        .buttonStyle(.plain)
                        .accessibilityHint(L10n.string("ui.number.hint"))
                } else {
                    weightCard(weight)
                }
            }
        }
    }

    private func weightCard(_ weight: HealthStatsStore.Weight) -> some View {
        HealthStatsCard(id: "healthStatsWeight", title: L10n.string("ui.detail.health.weight"),
                        caption: String(format: L10n.string("ui.healthstats.weight.caption"), weight.date),
                        headline: weight.value, isNumber: weight.number != nil) { EmptyView() } footer: { EmptyView() }
    }
}

/// HRV and resting HR with their usual range, a card each. Knows nothing of the screen it is on: Health
/// in Stats and the Performance screen both use it.
struct HealthTrendCards: View {
    let model: HealthStatsModel
    var openDay: (String) -> Void = { _ in }
    /// The day chosen, the same on each card that has it
    @State private var day: String?

    var body: some View {
        ForEach(model.trends) { trend in
            HealthStatsCard(id: "healthStats-\(trend.kind.rawValue)", title: trend.title, caption: trend.caption, headline: trend.headline, note: trend.usual) {
                TrendChart(trend: trend, axis: model.axis, day: $day)
            } footer: {
                ChartPointRow(points: trend.points, selected: $day, open: openDay)
                    .accessibilityIdentifier("healthStatsDay-\(trend.kind.rawValue)")
            }
        }
    }
}

private struct HealthStatsCard<Content: View, Footer: View>: View {
    /// Identifier of its text. On the whole card it would replace those inside
    let id: String
    let title: String
    let caption: String
    let headline: String?
    var note: String?
    /// The headline opens a card
    var isNumber = false
    @ViewBuilder let content: () -> Content
    /// Under the chart, and not hidden from VoiceOver
    @ViewBuilder let footer: () -> Footer

    var body: some View {
        DetailCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(title).font(Theme.Font.cardTitle).foregroundStyle(Theme.Color.textPrimary)
                    Text(caption).font(Theme.Font.cardSubtitle).foregroundStyle(Theme.Color.textSecondary)
                    if let note {
                        Text(note).font(Theme.Font.cardSubtitle).foregroundStyle(Theme.Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
                if let headline {
                    Text(headline).font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(Theme.Color.textPrimary)
                }
                if isNumber {
                    NumberTapMark()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(id)
            content()
                // The title, the average and its nights are read above
                .accessibilityHidden(true)
            footer()
        }
        .contentShape(Rectangle())
    }
}

private struct SleepBars: View {
    let sleep: HealthStatsModel.Sleep
    let axis: HealthStatsModel.Axis
    @Binding var night: String?

    var body: some View {
        Chart {
            ForEach(sleep.bars) { bar in
                // A tenth of a bar on each side is the gap to the next
                RectangleMark(xStart: .value("start", Double(bar.id) - 0.5 + Double(bar.length) * 0.1),
                              xEnd: .value("end", Double(bar.id + bar.length) - 0.5 - Double(bar.length) * 0.1),
                              yStart: .value("zero", 0.0), yEnd: .value("hours", bar.hours))
                    .foregroundStyle(Theme.Color.sleepLight)
                    .cornerRadius(2)
            }
            RuleMark(y: .value("average", sleep.averageHours))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
        .chartYScale(domain: 0...max(10, (sleep.bars.map(\.hours).max() ?? 0) + 0.5))
        .chartYAxis {
            AxisMarks(values: [0, 4, 8]) { value in
                AxisGridLine()
                AxisValueLabel { if let hours = value.as(Double.self) { Text("\(Int(hours))h") } }
            }
        }
        .healthDays(axis)
        .choosesChartPoint(sleep.points, selected: $night, byX: true)
        .frame(height: 130)
    }
}

private struct TrendChart: View {
    let trend: HealthStatsModel.Trend
    let axis: HealthStatsModel.Axis
    @Binding var day: String?

    private var color: SwiftUI.Color { Theme.color(trend.kind == .hrv ? .chart2 : .chart3) }

    var body: some View {
        Chart {
            ForEach(trend.band) { point in
                AreaMark(x: .value("day", Double(point.id)), yStart: .value("low", point.low), yEnd: .value("high", point.high),
                         series: .value("piece", "band \(point.piece)"))
                    .foregroundStyle(color.opacity(0.18))
            }
            ForEach(trend.dots) { dot in
                PointMark(x: .value("day", Double(dot.id)), y: .value(trend.title, dot.value))
                    .foregroundStyle(color.opacity(0.55))
                    .symbolSize(axis.days > 100 ? 8 : 26)
            }
            ForEach(trend.line) { point in
                LineMark(x: .value("day", Double(point.id)), y: .value(trend.title, point.value),
                         series: .value("piece", "line \(point.piece)"))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
        }
        .chartYScale(domain: trend.low...trend.high)
        .healthDays(axis)
        .choosesChartPoint(trend.points, selected: $day, byX: true)
        .frame(height: 130)
    }
}

private extension View {
    /// The same days on every card, so that they can be read one above the other
    func healthDays(_ axis: HealthStatsModel.Axis) -> some View {
        self.chartXScale(domain: -0.5...(Double(axis.days) - 0.5))
            .chartXAxis {
                AxisMarks(values: axis.ticks.map { Double($0.id) }) { value in
                    AxisValueLabel(anchor: value.index == 0 ? .topLeading : value.index == value.count - 1 ? .topTrailing : .top) {
                        if value.index < axis.ticks.count { Text(axis.ticks[value.index].label) }
                    }
                }
            }
    }
}
