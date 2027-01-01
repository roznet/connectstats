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

/// One day of Garmin's health data around its night, with the activities of the day.
///
/// The scores are Garmin's and labelled so. Nothing is coloured as good or bad: the average beside
/// a value is what it can be compared with.
struct HealthDayScreen: View {
    let store: HealthDayStore
    let onOpenActivity: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let model = store.model {
                    header(model)
                    if let note = model.note {
                        Text(note)
                            .font(Theme.Font.cardSubtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .frame(maxWidth: .infinity)
                            .accessibilityIdentifier("dayNote")
                    }
                    if let night = model.night {
                        NightCard(night: night)
                    } else if let message = model.nightMessage {
                        DetailCard {
                            Label(message, systemImage: "moon.zzz")
                                .font(Theme.Font.secondary)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                    }
                    tiles(model.tiles)
                    if let battery = model.battery {
                        BodyBatteryCard(battery: battery)
                    }
                    curvesStatus
                    activities
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, Theme.Spacing.s)
            .readableColumn()
        }
        .background(Theme.Color.background)
        .accessibilityIdentifier("healthDayScreen")
    }

    private func header(_ model: HealthDayModel) -> some View {
        HStack {
            step("chevron.left", "ui.day.previous", enabled: store.hasPrevious) { store.show(-1) }
            VStack(spacing: Theme.Spacing.xs) {
                Text(model.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Theme.Color.textPrimary)
                Text(model.subtitle)
                    .font(Theme.Font.cardSubtitle)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("dayTitle")
            step("chevron.right", "ui.day.next", enabled: store.hasNext) { store.show(1) }
        }
    }

    private func step(_ symbol: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.Color.card))
                .overlay(Circle().strokeBorder(Theme.Color.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(L10n.string(label))
        .accessibilityIdentifier(label == "ui.day.next" ? "dayNext" : "dayPrevious")
    }

    @ViewBuilder
    private func tiles(_ tiles: [HealthDayModel.Tile]) -> some View {
        if !tiles.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(tiles) { tile in
                    DetailCard {
                        Text(tile.caption)
                            .font(Theme.Font.metricCaption)
                            .foregroundStyle(Theme.Color.textSecondary)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(tile.value)
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(Theme.Color.textPrimary)
                            Text(tile.unit)
                                .font(Theme.Font.metricUnit)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        Text(tile.detail)
                            .font(Theme.Font.cardSubtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("dayTile-\(tile.id)")
                }
            }
        }
    }

    @ViewBuilder private var curvesStatus: some View {
        switch store.curves {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .unavailable:
            Text(L10n.string("ui.day.curves.unavailable"))
                .font(Theme.Font.cardSubtitle)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("dayCurvesUnavailable")
        case .loaded:
            EmptyView()
        }
    }

    private var activities: some View {
        ForEach(store.activities, id: \.id) { row in
            Button { onOpenActivity(row.id) } label: { ActivityCardView(row: row) }
                .buttonStyle(.plain)
        }
    }
}

private struct NightCard: View {
    let night: HealthDayModel.Night

    var body: some View {
        DetailCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(night.duration).font(.title.weight(.bold).monospacedDigit())
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text(night.times).font(Theme.Font.cardSubtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                Spacer()
                if let score = night.score {
                    VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                        Text(score).font(.title.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.Color.textPrimary)
                        Text(night.scoreCaption).font(Theme.Font.cardSubtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if !night.blocks.isEmpty {
                SleepStagesChart(blocks: night.blocks)
            }
            if !night.stageTimes.isEmpty {
                HStack(alignment: .top) {
                    ForEach(night.stageTimes) { entry in
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            HStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 3).fill(Theme.Color.sleep(entry.stage)).frame(width: 9, height: 9)
                                Text(entry.name).foregroundStyle(Theme.Color.textSecondary)
                            }
                            .font(Theme.Font.secondary)
                            Text(entry.text).font(Theme.Font.nightTitle)
                                .foregroundStyle(Theme.Color.textPrimary)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let nap = night.nap {
                Text(nap).font(Theme.Font.cardSubtitle).foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .accessibilityIdentifier("dayNight")
    }
}

/// The stages through the night: awake on top, deep at the bottom.
private struct SleepStagesChart: View {
    let blocks: [HealthDayModel.StageBlock]

    private func level(_ stage: NightRowModel.Stage) -> Double {
        switch stage {
        case .awake: return 3
        case .rem: return 2
        case .light: return 1
        case .deep: return 0
        }
    }

    var body: some View {
        Chart(blocks) { block in
            RectangleMark(xStart: .value("start", block.start), xEnd: .value("end", block.end),
                          yStart: .value("low", level(block.stage) + 0.15), yEnd: .value("high", level(block.stage) + 0.85))
                .foregroundStyle(Theme.Color.sleep(block.stage))
                .cornerRadius(3)
        }
        .chartXScale(domain: (blocks.first?.start ?? 0)...(blocks.map(\.end).max() ?? 1))
        .chartYScale(domain: 0...4)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: 98)
        // The time per stage below says it in words
        .accessibilityHidden(true)
    }
}

private struct BodyBatteryCard: View {
    let battery: HealthDayModel.Battery

    var body: some View {
        DetailCard {
            HStack {
                CardTitle(text: L10n.string("ui.day.battery"), symbol: "battery.75percent")
                Spacer()
                Text(battery.last).font(Theme.Font.cardSubtitle).foregroundStyle(Theme.Color.textSecondary)
            }
            chart
                .frame(height: 140)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(battery.accessibilityLabel)
                .accessibilityIdentifier("dayBodyBattery")
        }
    }

    private var chart: some View {
        Chart {
            if let night = battery.night {
                band(night, color: Theme.Color.sleepLight, opacity: 0.15)
            }
            ForEach(battery.activities) { activity in
                band(activity, color: Theme.Color.sport(activity.sport ?? .other), opacity: 0.4)
            }
            ForEach(battery.points) { point in
                LineMark(x: .value("time", point.time), y: .value("Body Battery", point.value),
                         series: .value("piece", point.piece))
                    .foregroundStyle(Theme.Color.accentInk)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
            }
            ForEach(battery.lonePoints) { point in
                PointMark(x: .value("time", point.time), y: .value("Body Battery", point.value))
                    .foregroundStyle(Theme.Color.accentInk)
                    .symbolSize(12)
            }
            if let wake = battery.wake {
                PointMark(x: .value("time", wake.time), y: .value("Body Battery", wake.value))
                    .foregroundStyle(Theme.Color.accentInk)
                    .annotation(position: .topTrailing) {
                        Text(wake.label).font(Theme.Font.pill).foregroundStyle(Theme.Color.textPrimary)
                    }
            }
        }
        .chartXScale(domain: battery.start...battery.end)
        // Room above 100 for the label of a full battery: below, it is on the line
        .chartYScale(domain: 0...118)
        .chartXAxis {
            AxisMarks(values: battery.ticks.map(\.time)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let time = value.as(Double.self), let tick = battery.ticks.first(where: { $0.time == time }) {
                        Text(tick.label)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: [0, 50, 100])
        }
    }

    private func band(_ band: HealthDayModel.Battery.Band, color: SwiftUI.Color, opacity: Double) -> some ChartContent {
        RectangleMark(xStart: .value("start", band.start), xEnd: .value("end", band.end),
                      yStart: .value("low", 0), yEnd: .value("high", 100))
            .foregroundStyle(color.opacity(opacity))
            .cornerRadius(3)
            .annotation(position: .overlay, alignment: band.sport == nil ? .bottomLeading : .top) {
                Text(band.name)
                    .font(Theme.Font.pill)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(2)
            }
    }
}
